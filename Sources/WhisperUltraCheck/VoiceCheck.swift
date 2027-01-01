import Foundation
import WhisperUltraKit

/// "Only my voice", from the first dictation to the finished text. The people are the Mac's own computer voices, written to files, so it
/// needs no recordings and makes no sound. Samantha is the owner. Needs both models (gets the small one if it's missing).
enum VoiceCheck {
    nonisolated(unsafe) static var bad = 0
    static func expect(_ ok: Bool, _ what: String, _ more: String = "") { print(ok ? "ok     " : "WRONG  ", what, ok ? "" : "– " + more); if !ok { bad += 1 } }

    /// `part` 1: getting to know the owner, and others. 2: the switch, “That was me”, starting over. They can run at the same time.
    static func run(_ part: Int) throws {
        guard ProcessInfo.processInfo.environment["WHISPER_ULTRA_HOME"] != nil else { print("needs WHISPER_ULTRA_HOME: it must not touch the voice you taught it"); exit(1) }
        if part == 1 { numbers() }
        guard SpeechEngine.isDownloaded(Settings().model) else { print("voice: the speech model is not there, so only the numbers were checked"); exit(bad == 0 ? 0 : 1) }
        try people(part)
        print(bad == 0 ? "voice \(part): all right" : "voice \(part): \(bad) wrong"); exit(bad == 0 ? 0 : 1)
    }

    /// How a voice is learned, with made-up voices.
    static func numbers() {
        var rng = SystemRandomNumberGenerator()
        func unit(_ v: [Float]) -> [Float] { let n = v.reduce(0) { $0 + $1 * $1 }.squareRoot(); return v.map { $0 / n } }
        func random() -> [Float] { unit((0..<VoiceEar.size).map { _ in Float.random(in: -1...1, using: &rng) }) }
        func near(_ v: [Float], _ far: Float) -> [Float] { let r = random(); return unit(zip(v, r).map { $0 + far * $1 }) }
        func sample(_ v: [Float], _ s: Double = 8, voiced: Float = 0.9) -> VoiceProfile.Sample { .init(voice: v, seconds: s, voiced: voiced, from: UUID()) }
        let me = random(), other = random()
        var p = VoiceProfile()
        _ = p.learn([sample(near(me, 0.5))]); _ = p.learn([sample(other)]); _ = p.learn([sample(near(me, 0.5))])
        expect(!p.isKnown && p.progress > 0.5 && p.progress < 1, "two dictations are not enough to know a voice", "\(p.progress)")
        _ = p.learn([sample(near(me, 0.5))])
        expect(p.isKnown && p.dictations == 3 && p.likeness(me) > 0.8 && p.likeness(other) < 0.3, "after three it knows who dictates most, not who came in between", "\(p.dictations) \(p.likeness(me)) \(p.likeness(other))")
        expect(!p.learn([sample(other)]) && p.dictations == 3, "it learns nothing from somebody else")
        expect(!p.learn([sample(near(me, 0.3)), sample(other)]), "nor when somebody else was in the room")
        expect(p.learn([sample(near(me, 0.5))]) && p.dictations == 4, "but from every dictation of the owner")
        // The voice changes a little every day.
        var now = me; for _ in 0..<150 { now = near(now, 0.12); _ = p.learn([sample(now)]) }
        let alike = zip(now, me).reduce(Float(0)) { $0 + $1.0 * $1.1 }
        expect(alike < 0.6 && p.likeness(now) > 0.7 && p.samples.count <= VoiceProfile.most, "it follows a voice that changes slowly", "\(alike) \(p.likeness(now)) \(p.samples.count)")
        let cold = random(); expect(!p.learn([sample(cold)]) && p.learn([sample(cold)], confirmed: true) && p.likeness(cold) > 0.9 && p.likeness(now) > 0.7, "“That was me” teaches it a voice it didn't know, next to the usual one")
        // In a loud café: the singer must not become the owner.
        let singer = random(); var fresh = VoiceProfile()
        expect(!p.learn([sample(singer)], confirmed: true, loud: true) && !p.learn([sample(singer)], loud: true) && p.likeness(singer) < 0.4 && p.learn([sample(near(now, 0.3))], loud: true), "where it is loud, “That was me” teaches nothing, but a clear voice still does", "\(p.likeness(singer))")
        for _ in 0..<5 { _ = fresh.learn([sample(singer)], loud: true) }
        expect(!fresh.isKnown && fresh.waiting.isEmpty, "and a song is not taken for the owner before the voice is known")
        let guest = random(); expect(!p.learn([sample(near(now, 0.3)), sample(guest)], confirmed: true) && p.likeness(guest) < 0.4, "with two voices in it, it doesn't guess whose is whose, and learns neither", "\(p.likeness(guest))")
        let back = try? JSONDecoder().decode(VoiceProfile.self, from: JSONEncoder().encode(p)); expect(back == p && back?.likeness(cold) == p.likeness(cold), "saved and read again: the same")
        expect(!WhoSpeaks.isOther(0.0, seconds: 1, voiced: 0.9) && !WhoSpeaks.isOther(0.0, seconds: 3, voiced: 0.2) && WhoSpeaks.isOther(0.05, seconds: 3, voiced: 0.9), "too short or whispered: it stays, in doubt for the owner")
        expect(WhoSpeaks.limit(standsOut: 25) == 1 && WhoSpeaks.limit(standsOut: 10) < 0.2 && WhoSpeaks.limit(standsOut: 14) < 0.5, "the less the voice stands out from the noise, the surer it has to be before it leaves somebody out")
        // The clearest seconds of the voice, kept for loud places.
        func talk(_ level: Float, noise: Float, _ s: Double = 6) -> [Float] {
            (0..<Int(s * 16_000)).map { i in Float.random(in: -noise...noise, using: &rng) + ((i / 4800) % 4 == 3 ? 0 : level * sin(Float(i) * 0.06)) }
        }
        var k = VoiceKeys()
        expect(!k.offer(talk(0.2, noise: 0.002, 2), likeness: 0.8, whispered: false, from: UUID()) && !k.isReady, "too short to keep")
        let first = UUID()
        expect(k.offer(talk(0.05, noise: 0.004), likeness: 0.6, whispered: false, from: first) && k.isReady && k.voice.count == Isolator.keyLength, "three seconds are kept", "\(k.voice.count)")
        expect(!k.offer(talk(0.3, noise: 0.001), likeness: 0.9, whispered: false, from: first), "one recording counts once")
        for _ in 0..<2 { _ = k.offer(talk(0.1, noise: 0.004), likeness: 0.7, whispered: false, from: UUID()) }
        expect(!k.offer(talk(0.03, noise: 0.01), likeness: 0.5, whispered: false, from: UUID()) && k.pieces.count == 3, "a worse one doesn't replace them", "\(k.pieces.map(\.score))")
        expect(k.offer(talk(0.3, noise: 0.002), likeness: 0.8, whispered: false, from: UUID()) && k.pieces.count == 3 && !k.pieces.contains { $0.from == first }, "a clearer one takes the place of the worst", "\(k.pieces.map(\.score))")
        let before = k.voice; _ = k.offer(talk(0.02, noise: 0.001), likeness: 0.6, whispered: true, from: UUID())
        expect(k.pieces.count == 4 && k.voice.count == Isolator.keyLength && k.voice != before, "a whisper is kept next to them, and both are followed")
        expect((try? JSONDecoder().decode(VoiceKeys.self, from: JSONEncoder().encode(k))) == k, "saved and read again: the same")
        // The original while the owner speaks, and hardly anything of the song while they don't. From 3 to 3.4 s they are very soft, and
        // from 4 to 5 s they say nothing: both are in the middle of what they say.
        func own(_ i: Int) -> Float { switch Double(i) / 16_000 { case 2..<3, 3.4..<4, 5..<6: 0.08; case 3..<3.4: 0.001; default: 0.0001 } }
        let n = 160_000, song = (0..<n).map { 0.1 * sin(Float($0) * 0.9) }, voice = (0..<n).map { own($0) * sin(Float($0) * 0.05) }
        let mixed = zip(song, voice).map { $0 + $1 }, all = { (a: Int, b: Int) in Array(mixed[a..<min(b, n)]) }
        var b = Blend(), out: [Float] = [], again = 0
        func put(_ z: (from: Int, sound: [Float])) { again += out.count - z.from; out = Array(out.prefix(z.from)) + z.sound }
        for a in stride(from: 0, to: n, by: 7_000) { put(b.add(Array(voice[a..<min(a + 7_000, n)]), original: all)) }
        let early = out.count; put(b.add([], last: true, original: all))
        var whole = Blend(); let once = whole.add(voice, last: true, original: all).sound
        func loud(_ a: Int, _ b: Int) -> Float { Loudness.steps(Array(out[a..<b])).max()! }
        func least(_ a: Int, _ b: Int) -> Float { Loudness.steps(Array(out[a..<b])).min()! }
        expect(out.count == n && early > n - 6_000 && zip(out, once).allSatisfy { abs($0 - $1) < 1e-5 }, "in pieces or in one go, the sound is the same", "\(out.count) \(early)")
        expect(loud(0, 26_000) < 0.001 && loud(102_000, n) < 0.001, "the song is gone while the owner is silent", "\(loud(0, 26_000)) \(loud(102_000, n))")
        expect(least(33_000, 95_000) > 0.06 && again > 5_000, "and nothing is taken out of the middle of what they say", "\(least(33_000, 95_000)) \(again)")
        expect(abs(b.spoken - 2.6) < 0.25 && b.share > -5, "it knows how long they spoke", "\(b.spoken) \(b.share)")
        var none = Blend(); _ = none.add([Float](repeating: 0.0005, count: 96_000), last: true) { Array(song[$0..<$1]) }
        expect(none.spoken == 0 && VoiceFilter.isDrowned(share: none.share, spoken: none.spoken, words: 9, sure: 1), "only a song: nothing of the owner", "\(none.share) \(none.spoken)")
        expect(!VoiceFilter.isDrowned(share: -22, spoken: 0.5, words: 11, sure: 0.85) && VoiceFilter.isDrowned(share: -22, spoken: 0.5, words: 2, sure: 0.96)
            && VoiceFilter.isDrowned(share: -22, spoken: 0.5, words: 9, sure: 0.5) && !VoiceFilter.isDrowned(share: -14, spoken: 0.5, words: 2, sure: 0.5), "a clear sentence counts even when it is faint, a scrap of a song doesn't")
        expect(!VoiceFilter.isTooUnsure(share: -3, sure: 0.70) && VoiceFilter.isTooUnsure(share: -7, sure: 0.73) && !VoiceFilter.isTooUnsure(share: -7, sure: 0.80)
            && VoiceFilter.isTooUnsure(share: -10, sure: 0.73) && VoiceFilter.isTooUnsure(share: -14, sure: 0.86) && !VoiceFilter.isTooUnsure(share: -14, sure: 0.92)
            && VoiceFilter.neededSure(for: -10) > VoiceFilter.neededSure(for: -7) && VoiceFilter.neededSure(for: -14) > VoiceFilter.neededSure(for: -10), "fainter voices in loud rooms smoothly require higher confidence before auto-typing")
        let tone = (0..<16_000).map { sin(Float($0) * 0.2) }
        for by in [15.0 / 16, 16.0 / 15] {
            let y = LiveTranscript.stretched(tone, by: by), off = (100..<y.count - 100).map { abs(y[$0] - sin(Float(Double($0) / by) * 0.2)) }.max()!
            expect(y.count == Int(16_000 * by) && off < 0.02, by < 1 ? "the same sound, a little faster" : "and a little slower", "\(y.count) \(off)")
        }
        expect(LiveTranscript.stretched([], by: 0.9).isEmpty && LiveTranscript.stretched([1], by: 1.1).count == 1, "also when there is hardly any")
        let old = try? JSONDecoder().decode(Settings.self, from: Data("{}".utf8)); expect(old?.onlyMyVoice == true, "it is on by default, also after an update")
    }

    static func say(_ who: String, _ text: String) throws -> [Float] {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("wu-\(UUID()).wav"); defer { try? FileManager.default.removeItem(at: f) }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/say"); p.arguments = ["-v", who, "-o", f.path, "--data-format=LEI16@16000", text]
        try p.run(); p.waitUntilExit()
        return load(f.path)
    }
    static func people(_ part: Int) throws {
        let hers = ["Please send the new pricing page to the design team before lunch, and tell them the checkout works again.",
                    "I looked at the numbers from last week. We should talk about the budget before the next meeting starts.",
                    "The train leaves at the end of the afternoon, so there is enough time to walk through the old town.",
                    "Could you water the plants in the kitchen while I am away, and open the windows for a little while?"]
        let his = "My brother bought a yellow bicycle yesterday, and he rides it through the forest every morning."
        let me = try hers.map { try say("Samantha", $0) }, him = try say("Daniel", his)
        let pause = [Float](repeating: 0, count: 9_600)
        let engine = SpeechEngine(), mic = Player(), own = OwnVoice(), ready = DispatchSemaphore(value: 0)
        var s = Settings(); s.keepMicReady = 0
        let d = Dictation(engine: engine, mic: mic, settings: s, voice: own)
        engine.onState = { if $0 == .ready { ready.signal() } }
        engine.prepare(s); ready.wait(); if part == 1 { engine.settle(1500) }      // it measures speed, too
        func settle() { _ = own.inspect { $0.dictations } }
        func bag(_ t: String) -> [String] { t.lowercased().split { !$0.isLetter }.map(String.init) }
        func has(_ text: String, _ want: String) -> Double { let g = Set(bag(text)), w = bag(want); return Double(w.filter(g.contains).count) / Double(w.count) }
        func dictate(_ x: [Float]) -> (how: String, r: Dictation.Result?) {
            let done = DispatchSemaphore(value: 0); nonisolated(unsafe) var out: (String, Dictation.Result?) = ("", nil)
            d.onEvent = { e, _ in
                switch e {
                case .finished(let r): out = ("typed", r); done.signal()
                case .stranger(let r): out = ("stranger", r); done.signal()
                case .unsure(let r): out = ("unsure", r); done.signal()
                case .drowned(let r): out = ("drowned", r); done.signal()
                case .nothingHeard: out = ("nothing", nil); done.signal()
                case .problem(let p): out = (p, nil); done.signal()
                default: break
                }
            }
            mic.sound = x; d.keyDown(nowMs()); usleep(UInt32(Double(x.count) / 16_000 * 1e6)); d.keyUp(nowMs()); if done.wait(timeout: .now() + 20) == .timedOut { out.0 = "no answer" }; usleep(150_000); settle()
            return out
        }
        let known = DispatchSemaphore(value: 0)      // its own: the engine can say "ready" twice, when the Neural Engine takes over
        own.set(true) { known.signal() }
        guard known.wait(timeout: .now() + 120) == .success else { expect(false, "the voice model is there", "\(own.state)"); return }
        expect(own.state == .learning(0), "it starts without knowing anybody", "\(own.state)")
        var r: (how: String, r: Dictation.Result?)
        if part == 1 { r = dictate(him); expect(r.how == "typed" && has(r.r?.text ?? "", his) > 0.8, "until it knows the voice, everybody is typed", "\(r)") }
        // Recordings from before, newest first; one is of somebody else.
        let ids = (0..<5).map { _ in UUID() }, old = Dictionary(uniqueKeysWithValues: zip(ids, me + [him]))
        if part == 2 {
            // The model's files are damaged, and later all right again.
            let fm = FileManager.default, good = VoiceEar.folder, broken = Settings.folder.appendingPathComponent("broken-model")
            try fm.createDirectory(at: Settings.folder, withIntermediateDirectories: true); try fm.copyItem(at: good, to: broken)
            for f in ["pyannote_segmentation.mlmodelc", "wespeaker_v2.mlmodelc"] { try Data("no".utf8).write(to: broken.appendingPathComponent(f + "/model.mil")); try Data("no".utf8).write(to: broken.appendingPathComponent(f + "/coremldata.bin")) }
            nonisolated(unsafe) var failures = 0
            own.onState = { if case .failed = $0 { failures += 1 } }
            VoiceEar.folder = broken
            func failed() -> Bool { if case .failed = own.state { true } else { false } }
            own.catchUp({ ids }, sound: { old[$0] }); settle(); settle()
            expect(failed() && failures == 1 && own.inspect { !$0.caughtUp }, "a damaged model: said once, and the older recordings still wait", "\(own.state) \(failures)")
            r = dictate(me[0]); expect(r.how == "typed" && has(r.r?.text ?? "", hers[0]) > 0.9 && failures == 1, "dictating goes on, everybody is typed", "\(r)")
            own.set(true) { known.signal() }; known.wait(); expect(failed() && failures == 2, "trying again without luck says so", "\(own.state) \(failures)")
            VoiceEar.folder = good; own.onState = nil
            own.set(true) { known.signal() }; known.wait(); expect(own.state == .learning(0), "trying again once the files are right: it works", "\(own.state)")
        }
        own.catchUp({ ids }, sound: { old[$0] }); while !own.inspect({ $0.caughtUp }) { usleep(50_000) }
        expect(own.state == .knows(4), "older recordings teach it the voice heard most", "\(own.state)")
        if part == 1 {
        r = dictate(me[0]); expect(r.how == "typed" && r.r?.others == 0 && has(r.r?.text ?? "", hers[0]) > 0.9, "the owner is typed", "\(r)")
        expect(own.state == .knows(5), "and every dictation teaches it more", "\(own.state)")
        r = dictate(him); expect(r.how == "stranger" && has(r.r?.text ?? "", his) > 0.8 && (r.r?.others ?? 0) > 2, "somebody else is not typed, but the history gets the words", "\(r)")
        expect(own.state == .knows(5), "and teaches it nothing", "\(own.state)")
        let length = Double(me[3].count) / 16; mic.stall = (length - 1300)..<(length + 900)
        r = dictate(me[3]); mic.stall = nil; expect(r.how == "typed" && has(r.r?.text ?? "", hers[3]) > 0.9, "the Mac was stuck while they let go: the end is there all the same", "\(r)")
        r = dictate(me[1] + pause + him + pause + me[2])
        let t = r.r?.text ?? ""
        expect(r.how == "typed" && has(t, hers[1]) > 0.9 && has(t, hers[2]) > 0.9, "taking turns: all the owner said is there", t)
        expect(["brother", "yellow", "bicycle", "forest", "rides"].allSatisfy { !t.lowercased().contains($0) } && (r.r?.others ?? 0) > 2, "and nothing the other one said", t)
        let whole = r.r?.whole.map { $0.copy(0, $0.count, whole: true) } ?? [], w = DispatchSemaphore(value: 0); nonisolated(unsafe) var again = ""
        d.readWhole(whole) { again = $0 ?? ""; w.signal() }; w.wait()
        expect(has(again, his) > 0.8 && has(again, hers[1]) > 0.9 && has(again, hers[2]) > 0.9, "read again on request, everybody is in it", again)
        // The best of three: something else may keep the Mac busy for a moment.
        var took = r.r.map { $0.readyAt - $0.releasedAt } ?? 1e9
        for _ in 0..<2 where took >= 1500 { r = dictate(me[1] + pause + him + pause + me[2]); if let x = r.r { took = min(took, x.readyAt - x.releasedAt) } }
        expect(took < 1500, String(format: "key up → text in %.0f ms", took))
        return }
        r = dictate(try say("Samantha", "Grocery list. Number one, apples and pears. Number two, bread from the bakery. Number three, a bottle of olive oil. Number four, tomatoes and onions. Number five, coffee for the office. Number six, dark chocolate."))
        let list = (r.r?.text ?? "").lowercased(); expect(["apples", "bakery", "olive", "tomatoes", "coffee", "chocolate"].allSatisfy { list.components(separatedBy: $0).count == 2 }, "a long list: every item once", list)
        own.set(false); s.onlyMyVoice = false; d.update(s)
        r = dictate(him); expect(r.how == "typed" && r.r?.others == 0 && has(r.r?.text ?? "", his) > 0.8 && own.state == .off && !own.isAwake, "switched off: anybody is typed, and the model takes no memory", "\(r) \(own.state)")
        s.onlyMyVoice = true; d.update(s); own.set(true) { known.signal() }; known.wait(); expect(own.state == .knows(5), "switched on again: still knows the owner, nothing about the guest", "\(own.state)")
        let both = SoundBuffer(); both.append(me[1] + pause + him); own.confirm(both, from: UUID()); settle()
        r = dictate(him); expect(r.how == "stranger" && own.state == .knows(5), "“That was me” with two people in it: the other one stays a stranger", "\(r) \(own.state)")
        let party = SoundBuffer(); party.append(him.map { $0 + Float.random(in: -0.06...0.06) }); own.confirm(party, from: UUID()); settle()
        expect(own.inspect { p in p.samples.allSatisfy { $0.confirmed != true } } && own.state == .knows(5), "“That was me” in a loud place: nothing is learned from it", "\(own.state)")
        let b = SoundBuffer(); b.append(him); own.confirm(b, from: UUID()); settle()
        r = dictate(him); expect(r.how == "typed", "“That was me”: from then on it is typed", "\(r)")
        own.set(false); settle(); expect(own.remembers, "also while it is off there is something to forget")
        own.set(true) { known.signal() }; known.wait()
        own.startOver(); settle(); expect(own.state == .learning(0) && !own.remembers && own.inspect { $0.samples.isEmpty && $0.waiting.isEmpty }, "“Forget it and start over” forgets everything", "\(own.state)")
        let mode = (try? FileManager.default.attributesOfItem(atPath: OwnVoice.file.path)[.posixPermissions] as? Int) ?? 0; expect(mode == 0o600, "only you can read the file", String(mode, radix: 8))
    }
}
