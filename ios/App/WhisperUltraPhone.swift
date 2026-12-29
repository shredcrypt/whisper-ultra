import AVFoundation
import SwiftUI
import WhisperUltraKit

@main struct WhisperUltraPhone: App {
    @State private var setup = Setup()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup { Home().environment(setup) }
            .onChange(of: phase, initial: true) { _, p in if p == .active { setup.look(again: true) } }
    }
}

/// What still has to be done before the keyboard works.
@MainActor @Observable final class Setup {
    enum Model: Equatable { case getting(Double), here, failed, full }
    var model = Model.getting(0)
    var micAllowed = false
    var micRefused = false
    var keyboard = false
    var worked = false
    var said: [Said] = []
    var unread: [KeptSounds.One] = []        // sounds that could not be turned into text
    private var busy = false
    private var tidied = false
    var ready: Bool { model == .here && micAllowed && keyboard }

    /// What is done already is known before the first picture, so that "Set up" does not flash by.
    init() {
        micAllowed = AVAudioApplication.shared.recordPermission == .granted
        keyboard = Shared.keyboardSeen
        if Shared.modelFailures < Shared.damaged, SpeechEngine.isDownloaded(.cohere2Nano) { model = .here }
    }

    /// `again`: also tries a download again that did not work.
    func look(again: Bool = false) {
        micAllowed = AVAudioApplication.shared.recordPermission == .granted
        micRefused = AVAudioApplication.shared.recordPermission == .denied
        keyboard = Shared.keyboardSeen
        refresh()
        if again { Task.detached(priority: .background) { _ = Said.sounds.all() } }      // deletes old ones
        getModel(again: again)
    }
    /// What the keyboard adds while the app is open.
    func refresh() {
        if worked != Shared.worked { worked = Shared.worked }
        let l = Said.all()
        if l != said { said = l }
        let u = Said.sounds.all().filter { $0.isGivenUp || $0.date.timeIntervalSinceNow < -900 }
        if u != unread { unread = u }
    }
    func getModel(again: Bool) {
        guard !busy else { return }
        // It would not start in the keyboard, again and again: its files are damaged.
        let damaged = Shared.modelFailures >= Shared.damaged, there = SpeechEngine.isDownloaded(.cohere2Nano)
        if there, !damaged {
            if !tidied { tidied = true; Task.detached(priority: .background) { Prepared.removeAll() } }
            if model != .here { model = .here }
            return
        }
        guard again || model != .failed && model != .full else { return }
        if damaged { Log.write("app: the speech model would not start, getting it afresh") }
        busy = true; model = .getting(0)
        UIApplication.shared.isIdleTimerDisabled = true      // a locked iPhone would stop the download
        Task {
            do {
                let progress: @Sendable (Double) -> Void = { p in Task { @MainActor in if case .getting = self.model { self.model = .getting(p) } } }
                if there { try await SpeechEngine.fetchAfresh(.cohere2Nano, progress: progress) } else { try await SpeechEngine.fetch(.cohere2Nano, progress: progress) }
                Shared.modelFailures = 0
                model = .here
            } catch {
                Log.write("app: the speech model did not download (\(error))")
                model = error is SpeechEngine.NoRoom ? .full : .failed
            }
            busy = false
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }
    func allowMic() {
        if micRefused { openSettings(); return }
        AVAudioApplication.requestRecordPermission { _ in Task { @MainActor in self.look() } }
    }
    func openSettings() { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
}

struct Home: View {
    @Environment(Setup.self) private var setup
    @State private var trial = ""
    @State private var clearing = false
    @State private var marks = Shared.marks
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            Form {
                if !setup.ready { steps }
                tryIt
                if setup.ready { choices }
                if !setup.said.isEmpty || !setup.unread.isEmpty { recent }
                if let d = Shared.worksUntil {
                    Section { } footer: { Text("Works until \(d.formatted(date: .abbreviated, time: .shortened)). The Mac it came from can renew it when this iPhone is near and unlocked.") }
                }
            }
            .navigationTitle("Whisper Ultra")
            .scrollDismissesKeyboard(.interactively)
        }
        .onChange(of: trial) { setup.look() }
        .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(1)); if setup.ready { setup.refresh() } else { setup.look() } } }
    }

    private var steps: some View {
        Section {
            Step(done: setup.model == .here, title: modelTitle, detail: setup.model == .full ? "The old copy does not start. Free up 1 GB on this iPhone, then try again." : "435 MB, once. Keep this app open.") {
                switch setup.model {
                case .getting(let p): ProgressView(value: p).accessibilityLabel("Download")
                case .failed, .full: Button("Try again") { setup.getModel(again: true) }
                case .here: EmptyView()
                }
            }
            Step(done: setup.micAllowed, title: "Allow the microphone", detail: "What you say stays on this iPhone.") {
                Button(setup.micRefused ? "Open Settings" : "Allow") { setup.allowMic() }
            }
            Step(done: setup.keyboard, title: "Turn on the keyboard",
                 detail: "Tap Keyboards, then switch on Whisper Ultra and Allow Full Access. Then try it below once.") {
                Button("Open Settings") { setup.openSettings() }
            }
        } header: { Text("Set up") } footer: {
            Text("iOS only lets a keyboard use the microphone with Full Access. Whisper Ultra sends nothing anywhere.")
        }
    }
    private var modelTitle: String {
        switch setup.model {
        case .getting(let p): "Getting the speech model, \(Int(p * 100))%"
        case .here: "Speech model"
        case .failed: "The speech model didn't download"
        case .full: "No space for a fresh speech model"
        }
    }

    private var tryIt: some View {
        Section {
            TextField("Tap here first", text: $trial, axis: .vertical).lineLimit(3...8).focused($typing)
        } header: { Text(setup.ready ? "Try it" : "Then try it here") } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Label("Tap the globe below the keyboard", systemImage: "globe")
                Label("Talk", systemImage: "waveform")
                Label("Tap the big key: the text is typed and your keyboard is back", systemImage: "hand.tap")
            }
            .font(.subheadline).padding(.top, 6)
        }
    }

    private var choices: some View {
        Section {
            Toggle("Full stops and commas", isOn: $marks).onChange(of: marks) { Shared.marks = marks }
        } footer: {
            Text("Off, “Running late, sorry. See you at 6:30.” is typed as “Running late sorry See you at 6:30”. Question marks stay. This counts in every app, because iOS doesn't tell a keyboard which one it is in.")
        }
    }

    private var recent: some View {
        var now = Shared.settings(); now.marks = marks ? .everywhere : .nowhere
        let shown = now
        return Section {
            ForEach(setup.unread, id: \.url) { o in
                VStack(alignment: .leading, spacing: 8) {
                    Text(o.isGivenUp ? "\(max(1, KeptSounds.count(o) / 16_000)) s that could not be turned into text" : "\(max(1, KeptSounds.count(o) / 16_000)) s that wait to be turned into text. The keyboard does it the next time it is open")
                    Text(o.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 20) {
                        if o.isGivenUp { Button("Try again") { Said.sounds.tryAgain(o); setup.refresh() }.accessibilityHint("The keyboard reads it the next time it is open") }
                        Button("Delete", role: .destructive) { Said.sounds.delete(o); setup.refresh() }
                    }
                }
                .buttonStyle(.borderless)
            }
            ForEach(setup.said) { s in
                VStack(alignment: .leading, spacing: 8) {
                    Button { UIPasteboard.general.string = shown.written(s.text, in: nil) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(shown.written(s.text, in: nil)).multilineTextAlignment(.leading).foregroundStyle(.primary)      // inside the label: a button centres its own text
                            Text("\(s.date.formatted(date: .abbreviated, time: .shortened))\(s.cleared == true ? ", you took it back" : s.typed ? "" : ", not typed")").font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .tint(.primary).accessibilityHint("Copies it")
                    if let all = s.heard {
                        Button { UIPasteboard.general.string = all } label: {
                            Text("You said: \(all)").multilineTextAlignment(.leading).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }
                        .tint(.secondary).accessibilityHint("Copies every word you said")
                    }
                }
                .buttonStyle(.borderless)      // two buttons in one row
            }
            Button("Clear", role: .destructive) { clearing = true }
                .confirmationDialog("Clear the last dictations?", isPresented: $clearing, titleVisibility: .visible) {
                    Button("Clear", role: .destructive) { Said.clear(); setup.look() }
                }
        } header: { Text("Last dictations") } footer: { Text("Tap one to copy it. “You said” has the words that were left out. The last \(Said.most) are kept, only on this iPhone.") }
    }
}

private struct Step<Action: View>: View {
    let done: Bool, title: String, detail: String
    @ViewBuilder let action: Action
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(done ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary)).accessibilityLabel(done ? "Done" : "To do")
            VStack(alignment: .leading, spacing: 6) {
                Text(title).fontWeight(.medium).foregroundStyle(done ? .secondary : .primary)
                if !done { Text(detail).font(.subheadline).foregroundStyle(.secondary); action }
            }
        }
        .padding(.vertical, 2)
    }
}
