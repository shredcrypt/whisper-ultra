#if os(macOS)
import AVFoundation
import AudioToolbox
import CoreAudio
import Foundation
import Synchronization

public struct MicDevice: Identifiable, Equatable, Sendable {
    public let id: AudioDeviceID; public let uid: String; public let name: String
    public init(id: AudioDeviceID, uid: String, name: String) { self.id = id; self.uid = uid; self.name = name }
}

/// The microphone, opened straight on Apple's audio unit: no engine graph, about 10 ms per block, and it can stay on for
/// a short while after a dictation so that the next one starts with the sound from just before the key went down.
public final class Microphone {
    public enum Failure: LocalizedError {
        case none, status(String, OSStatus)
        public var errorDescription: String? {
            switch self {
            case .none: L("No microphone is connected.")
            case .status(let what, let code): L("The microphone did not start ({1}, {2}).", what, code)
            }
        }
    }
    /// 16 kHz sound, on the audio worker thread, with the time (ms, like `nowMs`) of its last sample.
    public var onSound: ((UnsafeBufferPointer<Float>, Double) -> Void)?
    public var onStopped: ((String) -> Void)?
    public private(set) var isRunning = false
    private var _deviceName = ""
    public var deviceName: String {
        get { gate.withLock { _deviceName } }
        set { gate.withLock { _deviceName = newValue } }
    }

    private var unit: AudioUnit?
    private var device = AudioDeviceID(0)
    private var channels = 1
    private var rate = 48_000.0
    private var converter: AVAudioConverter?
    private var inFormat: AVAudioFormat!, outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    private var filter = RumbleFilter()

    // Written by the audio callback, read by the worker: a plain ring with two counters.
    private static let ringSize = 1 << 19           // 11 s, so a very busy Mac loses nothing
    private let ring = UnsafeMutablePointer<Float>.allocate(capacity: ringSize)
    private let written = Atomic<Int>(0)
    private let endTime = Atomic<UInt64>(0)          // bit pattern of a Double: ms of the last sample written
    /// The error, and which opening of the microphone it came from: the one before may report late.
    private let failed = Atomic<Int>(0), opened = Atomic<Int>(0)
    private var read = 0
    private let scratch = UnsafeMutablePointer<Float>.allocate(capacity: 8192 * 2)
    private let list = AudioBufferList.allocate(maximumBuffers: 2)
    private let wake = DispatchSemaphore(value: 0)
    private let control = DispatchQueue(label: "whisper-ultra.microphone", qos: .userInteractive)
    private var worker: Thread?
    private var wanted: [String] = [], nominal = 0.0, recovered: [Double] = []
    private var rateWatch: (AudioDeviceID, AudioObjectPropertyListenerBlock)?
    private var louder: (id: AudioDeviceID, was: Float, set: Float)?     // its volume before we turned it up
    private var full = true
    private let gate = NSLock()                      // the converter, between `control` and the worker

    public init() { ring.initialize(repeating: 0, count: Self.ringSize) }

    // MARK: Devices

    public static func devices() -> [MicDevice] {
        ids().compactMap { id in
            guard inputChannels(id) > 0, let uid = string(id, kAudioDevicePropertyDeviceUID), let name = string(id, kAudioObjectPropertyName) else { return nil }
            return MicDevice(id: id, uid: uid, name: name)
        }
    }
    /// First connected microphone of the list; "default" is whatever the Mac uses.
    public static func pick(_ wanted: [String]) -> MicDevice? {
        let all = devices()
        for w in wanted {
            if w == Settings.builtInMic {
                if let d = all.first(where: { number($0.id, kAudioDevicePropertyTransportType) == kAudioDeviceTransportTypeBuiltIn }) { return d }
                continue
            }
            if w == Settings.systemDefaultMic {
                var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size), a = address(kAudioHardwarePropertyDefaultInputDevice)
                AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
                if let d = all.first(where: { $0.id == id }) { return d }
            } else if let d = all.first(where: { $0.uid == w || $0.name == w }) { return d }
        }
        return all.first
    }
    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static func ids() -> [AudioDeviceID] {
        var a = address(kAudioHardwarePropertyDevices), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size) == noErr else { return [] }
        var out = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &out)
        return out
    }
    private static func string(_ id: AudioDeviceID, _ s: AudioObjectPropertySelector) -> String? {
        var a = address(s), size = UInt32(MemoryLayout<CFString?>.size), v: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr else { return nil }
        return v?.takeRetainedValue() as String?
    }
    private static func number(_ id: AudioDeviceID, _ s: AudioObjectPropertySelector) -> UInt32 {
        var a = address(s), size = UInt32(4), v: UInt32 = 0
        AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v)
        return v
    }
    private static func inputChannels(_ id: AudioDeviceID) -> Int {
        var a = address(kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeInput), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 16); defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, raw) == noErr else { return 0 }
        return UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self)).reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    // MARK: Volume

    /// Keeps the Mac's own microphone at full volume while it listens. Other apps (video calls) like to turn it down and leave it so.
    public func setFullVolume(_ on: Bool) { control.async { [self] in full = on; if !on { quieter() } } }
    public static func volume(_ id: AudioDeviceID) -> Float? {
        var a = address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeInput), size = UInt32(4), v: Float32 = 0
        guard AudioObjectHasProperty(id, &a), AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr else { return nil }
        return v
    }
    @discardableResult public static func setVolume(_ id: AudioDeviceID, _ v: Float) -> Bool {
        var a = address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeInput), v = Float32(v), can = DarwinBoolean(false)
        guard AudioObjectHasProperty(id, &a), AudioObjectIsPropertySettable(id, &a, &can) == noErr, can.boolValue else { return false }
        return AudioObjectSetPropertyData(id, &a, 0, nil, 4, &v) == noErr
    }
    /// Not while another app is recording: its sound would jump.
    private func turnUp() {
        // Somebody turned it down since: that is the volume to put back later.
        if full, let l = louder, l.id == device, let now = Self.volume(device), now < l.set - 0.01, !othersListen() { louder = nil }
        guard full, louder == nil, device != 0, Self.number(device, kAudioDevicePropertyTransportType) == kAudioDeviceTransportTypeBuiltIn,
              let was = Self.volume(device), was < 0.995, !othersListen(), Self.setVolume(device, 1) else { return }
        louder = (device, was, Self.volume(device) ?? 1)
        try? Data("\(was)".utf8).write(to: Self.volumeNote)
        Log.write(String(format: "microphone: volume was %.0f%%, turned up to full while listening", was * 100))
    }
    /// Is another app recording right now? Whisper Ultra's own use of the microphone doesn't count.
    private func othersListen() -> Bool { Self.busy(device, ifUnknown: !isRunning) }
    public static func busy(_ device: AudioDeviceID, ifUnknown: Bool = true) -> Bool {
        if number(device, kAudioDevicePropertyDeviceIsRunningSomewhere) == 0 { return false }
        func objects(_ of: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> [AudioObjectID]? {
            var a = Self.address(s, scope), size = UInt32(0)
            guard AudioObjectGetPropertyDataSize(of, &a, 0, nil, &size) == noErr else { return nil }
            var all = [AudioObjectID](repeating: 0, count: Int(size) / 4)
            guard size == 0 || AudioObjectGetPropertyData(of, &a, 0, nil, &size, &all) == noErr else { return nil }
            return all
        }
        guard let all = objects(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList, kAudioObjectPropertyScopeGlobal) else { return ifUnknown }
        // Some of the Mac's own helpers always say they are recording, without using any microphone: the device has to match.
        return all.contains {
            Self.number($0, kAudioProcessPropertyIsRunningInput) != 0 && Self.number($0, kAudioProcessPropertyPID) != UInt32(getpid())
                && objects($0, kAudioProcessPropertyDevices, kAudioObjectPropertyScopeInput)?.contains(device) == true
        }
    }
    /// Puts it back, unless somebody chose another volume meanwhile.
    private func quieter() {
        guard let l = louder else { return }
        louder = nil; try? FileManager.default.removeItem(at: Self.volumeNote)
        if let v = Self.volume(l.id), abs(v - l.set) < 0.01 { Self.setVolume(l.id, l.was) }
    }
    /// The volume to go back to, on disk only while it is turned up.
    public static let volumeNote = Settings.folder.appendingPathComponent("microphone-volume")
    /// At the start: a crash while listening left it at full, so put it back now.
    public static func repairVolume() {
        guard let was = (try? String(contentsOf: volumeNote, encoding: .utf8)).flatMap(Float.init) else { return }
        guard let d = pick([Settings.builtInMic]), !busy(d.id) else { return }      // another app is recording: next time
        try? FileManager.default.removeItem(at: volumeNote)
        if let v = volume(d.id), v > 0.99, setVolume(d.id, was) { Log.write(String(format: "microphone: volume put back to %.0f%% after an unexpected end", was * 100)) }
    }
    /// Before Whisper Ultra quits.
    public func restoreVolume() { control.sync { quieter() } }

    // MARK: Start and stop

    /// Prepares the microphone without turning it on, so that the key press only has to start it.
    public func prepare(_ wanted: [String]) { control.async { [self] in if !isRunning { try? open(wanted) } } }

    public func start(_ wanted: [String], done: @escaping (Result<Double, Error>) -> Void) {
        let t = nowMs()
        control.async { [self] in
            do {
                // A better one may have been plugged in since: the first of the list that is there now counts, not the one opened before.
                let same = unit != nil && Self.pick(wanted)?.id == device
                self.wanted = wanted
                if isRunning, same { done(.success(0)); turnUp(); return }
                if !same { if isRunning { close() }; try open(wanted) }
                guard let unit else { throw Failure.none }
                fresh()
                turnUp()
                var err = AudioOutputUnitStart(unit)
                if err != noErr { close(); try open(wanted); err = AudioOutputUnitStart(self.unit!) }   // the device changed under us
                guard err == noErr else { throw Failure.status("start", err) }
                isRunning = true
                startWorker()
                done(.success(nowMs() - t))
            } catch { close(); done(.failure(error)) }
        }
    }
    public func stop() {
        control.async { [self] in
            guard isRunning, let unit else { return }
            isRunning = false
            AudioOutputUnitStop(unit)
            quieter()
            wake.signal()
        }
    }
    public func renew() { control.async { [self] in close() } }
    private func fresh() { gate.withLock { read = written.load(ordering: .acquiring); converter?.reset(); filter = RumbleFilter() } }
    /// The sound stopped or its format changed while recording: open the microphone again and go on.
    private func recover(_ why: String) {
        guard isRunning else { close(); return }
        // A headset may change twice while it goes from music to talking. More often than that and it is not going to work.
        recovered = recovered.filter { nowMs() - $0 < 3000 }
        let name = deviceName, again = recovered.count >= 3
        Log.write("microphone: \(name) \(why)\(again ? "" : ", opening it again")")
        recovered.append(nowMs())
        close()
        if !again, (try? open(wanted)) != nil, let unit {
            fresh()
            turnUp()
            if AudioOutputUnitStart(unit) == noErr { isRunning = true; return }
            close()
        }
        onStopped?(name)
    }
    /// The list of devices changed: let go of the old one unless it is in use and still there. `start` picks anew each time.
    public func devicesChanged(_ wanted: [String]) {
        control.async { [self] in
            let now = Self.pick(wanted)?.id
            guard device != 0, now != device, !(isRunning && Self.ids().contains(device)) else { return }
            let was = isRunning, name = deviceName
            close()
            if was { onStopped?(name) }
            try? open(wanted)
        }
    }

    private func open(_ wanted: [String]) throws {
        guard let d = Self.pick(wanted) else { throw Failure.none }
        if unit != nil, d.id == device, Self.nominalRate(d.id) == nominal { return }
        close()
        var desc = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput,
                                             componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let comp = AudioComponentFindNext(nil, &desc) else { throw Failure.none }
        var u: AudioUnit?
        func check(_ s: OSStatus, _ what: String) throws { if s != noErr { if let u { AudioComponentInstanceDispose(u) }; throw Failure.status(what, s) } }
        try check(AudioComponentInstanceNew(comp, &u), "open")
        let unit = u!
        var on: UInt32 = 1, off: UInt32 = 0, id = d.id
        let four = UInt32(4)
        try check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, &on, four), "input")
        try check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, &off, four), "output")
        try check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, four), "device")
        var hw = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try check(AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 1, &hw, &size), "format")
        guard hw.mSampleRate > 0, hw.mChannelsPerFrame > 0 else { try check(-1, "format"); return }
        let ch = min(2, Int(hw.mChannelsPerFrame))
        var f = AudioStreamBasicDescription(mSampleRate: hw.mSampleRate, mFormatID: kAudioFormatLinearPCM,
                                            mFormatFlags: kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
                                            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: UInt32(ch), mBitsPerChannel: 32, mReserved: 0)
        try check(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &f, size), "format")
        var a = Self.address(kAudioDevicePropertyBufferFrameSize), frames = UInt32(hw.mSampleRate / 100)
        AudioObjectSetPropertyData(d.id, &a, 0, nil, four, &frames)   // about 10 ms; the device may round it, which is fine
        var most: UInt32 = 8192
        AudioUnitSetProperty(unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &most, four)
        var cb = AURenderCallbackStruct(inputProc: { ref, flags, time, bus, frames, _ in
            Unmanaged<Microphone>.fromOpaque(ref).takeUnretainedValue().render(flags, time, bus, frames)
        }, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        try check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0, &cb, UInt32(MemoryLayout<AURenderCallbackStruct>.size)), "callback")
        try check(AudioUnitInitialize(unit), "prepare")
        nominal = Self.nominalRate(d.id)
        self.wanted = wanted
        opened.add(1, ordering: .relaxed)
        gate.withLock {
            self.unit = unit; device = d.id; _deviceName = d.name; channels = ch; rate = hw.mSampleRate
            inFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false)
            converter = AVAudioConverter(from: inFormat, to: outFormat)
            converter?.sampleRateConverterQuality = AVAudioQuality.high.rawValue
            converter?.primeMethod = .none
        }
        let id2 = d.id
        let changed: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, device == id2, Self.nominalRate(id2) != nominal else { return }
            recover("changed its sample rate")
        }
        var ra = Self.address(kAudioDevicePropertyNominalSampleRate)
        if AudioObjectAddPropertyListenerBlock(id2, &ra, control, changed) == noErr { rateWatch = (id2, changed) }
    }
    private static func nominalRate(_ id: AudioDeviceID) -> Double {
        var a = address(kAudioDevicePropertyNominalSampleRate), size = UInt32(8), v = 0.0
        AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v)
        return v
    }
    private func close() {
        if let (id, block) = rateWatch { var ra = Self.address(kAudioDevicePropertyNominalSampleRate); AudioObjectRemovePropertyListenerBlock(id, &ra, control, block); rateWatch = nil }
        if let unit { AudioOutputUnitStop(unit); AudioUnitUninitialize(unit); AudioComponentInstanceDispose(unit) }
        quieter()
        unit = nil; device = 0; isRunning = false
        wake.signal()
    }

    // MARK: Sound

    /// Runs on the system's real-time audio thread: no locks, no memory requests.
    private func render(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ time: UnsafePointer<AudioTimeStamp>, _ bus: UInt32, _ frames: UInt32) -> OSStatus {
        let n = Int(frames)
        guard let unit, n <= 8192 else { return noErr }
        list.count = channels
        for c in 0..<channels { list[c] = AudioBuffer(mNumberChannels: 1, mDataByteSize: frames * 4, mData: scratch + c * 8192) }
        let s = AudioUnitRender(unit, flags, time, bus, frames, list.unsafeMutablePointer)
        guard s == noErr else { failed.store(opened.load(ordering: .relaxed) << 32 | Int(UInt32(bitPattern: s)), ordering: .relaxed); wake.signal(); return s }
        let at = written.load(ordering: .relaxed), mask = Self.ringSize - 1
        if channels == 2 { for i in 0..<n { ring[(at + i) & mask] = (scratch[i] + scratch[8192 + i]) * 0.5 } }
        else { for i in 0..<n { ring[(at + i) & mask] = scratch[i] } }
        let start = Double(AudioConvertHostTimeToNanos(time.pointee.mHostTime)) / 1e6
        endTime.store((start + Double(n) / rate * 1000).bitPattern, ordering: .relaxed)
        written.store(at + n, ordering: .releasing)
        wake.signal()
        return noErr
    }

    private func startWorker() {
        guard worker == nil else { return }
        let t = Thread { [self] in
            while true { wake.wait(); autoreleasepool { drain() } }
        }
        t.qualityOfService = .userInteractive; t.name = "whisper-ultra.sound"; t.start()
        worker = t
    }
    private func drain() {
        let bad = failed.exchange(0, ordering: .relaxed)
        if bad != 0 { control.async { [self] in if bad >> 32 == opened.load(ordering: .relaxed) { recover("stopped sending sound (\(Int32(truncatingIfNeeded: bad)))") } } }
        gate.lock(); defer { gate.unlock() }
        let end = written.load(ordering: .acquiring), stamp = Double(bitPattern: endTime.load(ordering: .relaxed))
        if end - read > Self.ringSize { Log.write("microphone: the Mac was too busy, some sound was lost"); read = end - Self.ringSize / 2 }
        let n = end - read
        guard n > 0, let converter, let input = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: AVAudioFrameCount(n)) else { return }
        let p = input.floatChannelData![0], mask = Self.ringSize - 1
        for i in 0..<n { p[i] = ring[(read + i) & mask] }
        read = end
        input.frameLength = AVAudioFrameCount(n)
        guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: AVAudioFrameCount(Double(n) * 16_000 / rate) + 64) else { return }
        var given = false, err: NSError?
        converter.convert(to: out, error: &err) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true; status.pointee = .haveData; return input
        }
        let m = Int(out.frameLength)
        guard m > 0 else { return }
        filter.run(out.floatChannelData![0], m)
        onSound?(UnsafeBufferPointer(start: out.floatChannelData![0], count: m), stamp)
    }
}
#endif
