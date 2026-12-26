import AppKit
import SwiftUI
import WhisperUltraKit

/// "Only my voice": switching it, what it says on the screen, and putting back what was left out by mistake.
extension AppState {
    func startOwnVoice() {
        own.onState = { s in DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.ownVoiceChanged(s) } } }
        own.onFilterMissing = { m in DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.filterMissing = m } } }
        own.onSample = { h in DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.voiceSample = h } } }
        own.filter.lacking = { DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.tell(AppState.noSample) } } }
        own.onRemembers = { r in DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.voiceRemembered = r } } }
        own.filter.failed = { DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.tell(L("Picking your voice out of loud music isn't working right now, so songs may get typed. Quit Whisper Ultra and open it again to fix that.")) } } }
        followOwnVoice()
    }
    static var noSample: String { L("It's loud here, and I can't pick out your voice yet, so songs may get typed. Dictate a few sentences somewhere quiet once, and I can.") }
    /// Also "Try Again". The voice is known at once when there are recordings from before.
    func followOwnVoice() {
        let own = own, voices = voices
        own.set(settings.onlyMyVoice) {
            own.catchUp({
                voices.queue.sync { voices.notes(60) }.filter { $0.guest != true && ($0.others ?? 0) == 0 && !$0.text.isEmpty }.map(\.id)
            }, sound: { id in voices.queue.sync { voices.sound(id) } })
        }
    }
    func ownVoiceChanged(_ s: OwnVoice.State) {
        let old = ownVoice
        ownVoice = s
        switch (old, s) {
        case (.learning, .knows): tell(L("I know your voice now. From here on, only you are typed."))
        case (.off, .knows) where sayOwnVoice, (.downloading, .knows) where sayOwnVoice: tell(L("Only your voice is typed now."))
        case (.off, .learning) where sayOwnVoice, (.downloading, .learning) where sayOwnVoice: tell(L("I'm getting to know your voice. Until then, everybody is typed."))
        case (_, .failed(let why)): tell(L(why) + sentenceGap + L("You can try again in Settings."))
        default: break
        }
        if s != .downloading { sayOwnVoice = false }
        onChange?()
    }
    func toggleOwnVoice() {
        sayOwnVoice = !settings.onlyMyVoice            // said once it really works
        settings.onlyMyVoice.toggle()
        if !settings.onlyMyVoice { tell(L("Anyone can dictate now.")) }
    }
    var ownVoiceNote: String {
        switch ownVoice {
        case .off: L("Off: anyone can dictate. Nothing is learned from voices or edits until you turn it on again.")
        case .downloading: L("Getting the small voice model (13 MB). Until then, everybody is typed.")
        case .failed(let why): L(why)
        case .learning(let p): L("Getting to know your voice: {1}%. Dictate somewhere quiet for this. Until then, everybody is typed, so let nobody else try it yet.", Int(p * 100))
        case .knows(let n) where !voiceSample: L("Leaves out other people. Songs too, once you've dictated a few sentences somewhere quiet. Knows your voice from {1} dictations. Turn it off before somebody else tries.", n)
        case .knows(let n): L("Leaves out other people, and songs where it's loud. Knows your voice from {1} dictations and gets better as you talk. Turn it off before somebody else tries.", n)
        }
    }

    // MARK: "That was me"

    /// Something was left out, and the recording is still there to put it back.
    func canPutBack(_ h: HistoryItem) -> Bool { h.others != nil && (h.voice == true || leftOut?.id == h.id) }
    func thatWasMe(_ id: UUID) {
        guard !puttingBack.contains(id) else { return }
        puttingBack.insert(id)
        let kept = leftOut?.id == id ? leftOut?.sound : nil, voices = voices, read = readAgain
        voices.queue.async {
            guard let x = kept?.copy(0, kept!.count, whole: true) ?? voices.sound(id) else {
                DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.putBack(id, nil, [], why: L("The recording is gone, so I can't put it back.")) } }
                return
            }
            read(x) { text in
                DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.putBack(id, text, x, why: L("That didn't work just now. Please try again in a moment.")) } }
            }
        }
    }
    private func putBack(_ id: UUID, _ text: String?, _ x: [Float], why: String) {
        puttingBack.remove(id)
        guard let i = history.firstIndex(where: { $0.id == id }) else { return }
        guard let text, !text.isEmpty else { tell(why); Log.write("voice: could not put back what was left out"); return }
        history[i].text = text; history[i].others = nil; history[i].note = later("Put back")
        History.save(history)
        if leftOut?.id == id { leftOut = nil }
        voices.queue.async { [voices] in voices.change(id) { $0.text = text; $0.raw = []; $0.others = nil } }
        let b = SoundBuffer(); b.append(x); own.confirm(b, from: id)
        paster.copy(text)
        tell(L("The whole text is back and copied: press ⌘V where you want it."))
        onChange?()
    }
}

struct OwnVoiceRow: View {
    @Bindable var app: AppState
    @Kept private var forgetting = false
    var body: some View {
        Row(L("Only my voice"), app.ownVoiceNote) { Toggle(L("Only my voice"), isOn: $app.settings.onlyMyVoice) }
        if case .failed = app.ownVoice { Button(L("Try again")) { app.followOwnVoice() } }
        else if app.filterMissing, app.settings.onlyMyVoice {
            Row(L("Loud places"), L("The part that takes your voice out of loud music (57 MB) could not be downloaded, so songs may get typed. Check the internet connection.")) { Button(L("Try again")) { app.followOwnVoice() } }
        }
        if app.voiceRemembered {
            Button(L("Learn my voice again…")) { forgetting = true }.buttonStyle(.link)
                .confirmationDialog(L("Learn your voice again?"), isPresented: $forgetting) {
                    Button(L("Forget it and start over"), role: .destructive) { app.own.startOver() }
                } message: { Text(L("What is known about your voice is deleted, also the few seconds of it that are kept on this Mac for loud places. Your voice is learned afresh from your next dictations while “Only my voice” is on. Until then, everybody is typed.")) }
        }
    }
}
