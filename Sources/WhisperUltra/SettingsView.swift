import WhisperUltraKit
import SwiftUI

struct Row<Control: View>: View {
    let title: String, note: String?
    @ViewBuilder let control: Control
    init(_ title: String, _ note: String? = nil, @ViewBuilder control: () -> Control) { self.title = title; self.note = note; self.control = control() }
    var body: some View {
        LabeledContent {
            control.labelsHidden()
        } label: {
            Text(title)
            if let note { Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct SettingsView: View {
    @Bindable var app: AppState
    @AppStorage("advanced") private var advanced = false
    @Kept private var newWords = ""
    @Kept private var aliasFor: String?
    @Kept private var alias = ""
    @Kept private var newTrigger = ""
    @Kept private var newExpansion = ""
    @Kept private var snippetError: String?
    @Kept private var confirmDelete: SpeechModel?
    @Kept private var deletingVoices = false

    private static let languages: [(String, String)] = [
        ("auto", "Automatic"), ("en", "English"), ("es", "Spanish"), ("fr", "French"), ("de", "German"), ("it", "Italian"),
        ("pt", "Portuguese"), ("nl", "Dutch"), ("pl", "Polish"), ("el", "Greek"),
        ("ar", "Arabic"), ("ja", "Japanese"), ("zh", "Chinese"), ("vi", "Vietnamese"), ("ko", "Korean"),
        ("sv", "Swedish"), ("da", "Danish"), ("fi", "Finnish"), ("cs", "Czech"), ("sk", "Slovak"), ("hu", "Hungarian"),
        ("ro", "Romanian"), ("bg", "Bulgarian"), ("hr", "Croatian"), ("sl", "Slovenian"), ("et", "Estonian"),
        ("lv", "Latvian"), ("lt", "Lithuanian"), ("mt", "Maltese"), ("ru", "Russian"), ("uk", "Ukrainian")
    ]

    var body: some View {
        Form {
            if !app.isReady || app.handyRunning || app.formerRunning || isFailed { SetupSection(app: app) }
            Section("Transcription") {
                Row("Transcribe with", "Your voice never leaves this Mac.") { Text("This Mac").foregroundStyle(.secondary) }
                Row("Language") {
                    Picker("Language", selection: $app.settings.language) { ForEach(Self.languages, id: \.0) { Text($0.1).tag($0.0) } }.fixedSize()
                }
                if !app.settings.model.supports(language: app.settings.language) {
                    let rec: SpeechModel = SpeechModel.cohere2Nano.supports(language: app.settings.language) ? .cohere2Nano : .v3
                    Row("\(app.settings.model.label) doesn't support this language", "\(rec.label) supports it on this Mac.") {
                        Button(SpeechEngine.isDownloaded(rec) ? "Use \(rec.label)" : "Download \(rec.label)") { app.settings.model = rec }
                    }
                }
                OwnVoiceRow(app: app)
                Row("Live preview", app.settings.streaming ? "Shows your words while you speak. A dotted line marks a word it is unsure about." : "Turn on Streaming transcription in Advanced to use live preview.") {
                    Toggle("Live preview", isOn: $app.settings.livePreview)
                        .disabled(!app.settings.streaming)
                }
                dictionary
                snippetsSection
                Row("Clean up transcripts", Cleanup.problem ?? "Off by default. Apple's text model on this Mac tidies the text, which adds a second or two.") {
                    Toggle("Clean up transcripts", isOn: $app.settings.cleanup).disabled(Cleanup.problem != nil)
                }
                Row("Raw audio", "Paste the recording as a sound file instead of turning it into text. The files count towards the space for recordings.") { Toggle("Raw audio", isOn: $app.settings.rawAudio) }
            }
            Section("Shortcut") {
                Row("Key") {
                    Picker("Key", selection: $app.settings.shortcutKey) { ForEach(ShortcutKey.allCases, id: \.self) { Text($0.label).tag($0) } }.fixedSize()
                }
                Row("Dictation shortcut", hint) {
                    Picker("Dictation shortcut", selection: $app.settings.shortcutMode) {
                        Text("Auto").tag(ShortcutMode.auto); Text("Hold").tag(ShortcutMode.hold); Text("Toggle").tag(ShortcutMode.toggle)
                    }.pickerStyle(.segmented).fixedSize()
                }
            }
            microphone
            recordings
            Section {
                Button { advanced.toggle() } label: {
                    HStack { Text("Advanced"); Spacer(); Image(systemName: "chevron.right").rotationEffect(.degrees(advanced ? 90 : 0)).foregroundStyle(.secondary) }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityValue(advanced ? "Open" : "Closed")
            }
            if advanced { advancedSections }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .confirmationDialog("Delete \(confirmDelete?.label ?? "")?", isPresented: .init(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Delete", role: .destructive) { if let m = confirmDelete { try? SpeechEngine.delete(m); confirmDelete = nil; refresh += 1 } }
        } message: { Text("It can be downloaded again at any time.") }
        .overlay(alignment: .bottom) {
            if app.saveFailed { Text("Your settings could not be saved. Check that the Mac has free space.").padding(10).background(.bar, in: Capsule()).padding() }
        }
    }
    @Kept private var refresh = 0
    private var isFailed: Bool { if case .failed = app.modelState { true } else { false } }
    private var hint: String {
        switch app.settings.shortcutMode {
        case .auto: "Hold to talk, or tap to start and tap again to finish. Escape cancels."
        case .hold: "Records while you hold the key. Escape cancels."
        case .toggle: "Tap to start, tap again to finish. Escape cancels."
        }
    }

    // MARK: Dictionary

    private var dictionary: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Your dictionary")
                Text("Names and terms to spell your way. Click a word to add how it gets misheard.").font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                TextField("Add words", text: $newWords, prompt: Text("Add words, separated by commas")).textFieldStyle(.roundedBorder).labelsHidden().onSubmit(addWords)
                Button("Add", action: addWords).disabled(newWords.trimmingCharacters(in: .whitespaces).isEmpty || app.settings.dictionary.count >= 100)
            }
            let full = app.settings.dictionary.count >= 100 ? "The dictionary is full (100 words). Remove one to add another." : nil
            if full != nil || app.skippedNote != nil { Text([app.skippedNote, full].compactMap { $0 }.joined(separator: " ")).font(.callout).foregroundStyle(.secondary) }
            Flow(spacing: 6) {
                ForEach(app.settings.dictionary) { e in
                    HStack(spacing: 5) {
                        Button { if let old = app.settings.dictionary.first(where: { $0.id == aliasFor }) { saveAlias(old) }; alias = ""; aliasFor = e.id } label: {
                            Text(e.term) + Text(e.aliases.isEmpty ? "" : "  ← " + e.aliases.joined(separator: ", ")).foregroundStyle(.secondary)
                        }.buttonStyle(.plain).lineLimit(1)
                        Button { app.settings.dictionary.removeAll { $0.id == e.id } } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)) }
                            .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Remove \(e.term)").help("Remove \(e.term)")
                    }
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(.quaternary.opacity(0.6), in: Capsule())
                    .popover(isPresented: .init(get: { aliasFor == e.id }, set: { if !$0 { saveAlias(e); aliasFor = nil } })) {
                        // Also when it closes with the whole window: what was typed is never dropped.
                        aliasEditor(e).onDisappear { if aliasFor == nil || aliasFor == e.id { saveAlias(e) } }
                    }
                }
            }
        }
    }
    private func aliasEditor(_ e: DictionaryEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("When it writes…").font(.headline)
            ForEach(e.aliases, id: \.self) { a in
                HStack { Text(a); Spacer(); Button("Remove") { edit(e) { $0.aliases.removeAll { $0 == a } } }.buttonStyle(.link) }
            }
            if e.aliases.count < 8 {
                TextField("Misspelling", text: $alias).textFieldStyle(.roundedBorder).onSubmit { saveAlias(e) }
            }
            Text("…it is changed to “\(e.term)”.").foregroundStyle(.secondary)
        }.padding(14).frame(width: 260)
    }
    private func saveAlias(_ e: DictionaryEntry) {
        let a = alias.trimmingCharacters(in: .whitespacesAndNewlines); alias = ""
        guard !a.isEmpty else { return }
        edit(e) { w in if w.aliases.count < 8, !w.aliases.contains(where: { $0.caseInsensitiveCompare(a) == .orderedSame }) { w.aliases.append(a) } }
    }
    private func edit(_ e: DictionaryEntry, _ f: (inout DictionaryEntry) -> Void) {
        if let i = app.settings.dictionary.firstIndex(where: { $0.id == e.id }) { f(&app.settings.dictionary[i]) }
    }
    private func addWords() {
        for w in newWords.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) where !w.isEmpty && w.count <= 50 && app.settings.dictionary.count < 100 {
            if !app.settings.dictionary.contains(where: { $0.id == w.lowercased() }) { app.settings.dictionary.append(.init(term: w)) }
        }
        newWords = ""
    }

    // MARK: Voice snippets

    private var snippetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Voice snippets")
                Text("Say a short phrase to insert longer text. It also works inside a sentence, so pick words you don't say otherwise, like “insert my email”.").font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                TextField("Trigger", text: $newTrigger, prompt: Text("When you say…")).textFieldStyle(.roundedBorder).labelsHidden().frame(maxWidth: 165)
                    .onChange(of: newTrigger) { snippetError = nil }
                TextField("Expansion", text: $newExpansion, prompt: Text("Type this instead…")).textFieldStyle(.roundedBorder).labelsHidden().onSubmit(addSnippet)
                    .onChange(of: newExpansion) { snippetError = nil }
                Button("Add", action: addSnippet).disabled(newTrigger.trimmingCharacters(in: .whitespaces).isEmpty || newExpansion.trimmingCharacters(in: .whitespaces).isEmpty || app.settings.snippets.count >= 100)
            }
            if let snippetError {
                Text(snippetError).font(.callout).foregroundStyle(.orange)
            }
            if app.settings.snippets.count >= 100 {
                Text("The snippet list is full (100 snippets). Remove one to add another.").font(.callout).foregroundStyle(.secondary)
            }
            if !app.settings.snippets.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(app.settings.snippets) { s in
                        HStack(spacing: 8) {
                            Text(s.trigger).fontWeight(.medium).lineLimit(1)
                            Text("→").foregroundStyle(.secondary)
                            Text(s.expansion).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                            Spacer()
                            Button { app.settings.snippets.removeAll { $0.id == s.id } } label: {
                                Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                            }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Remove snippet \(s.trigger)")
                        }
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
        }
    }
    private func addSnippet() {
        let t = newTrigger.trimmingCharacters(in: .whitespacesAndNewlines)
        let e = newExpansion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !e.isEmpty else { return }
        if t.count > 80 { snippetError = "Trigger must be 80 characters or fewer."; return }
        if e.count > 500 { snippetError = "Expansion must be 500 characters or fewer (\(e.count)/500)."; return }
        if app.settings.snippets.contains(where: { $0.id == t.lowercased() }) {
            snippetError = "A snippet for “\(t)” already exists."
            return
        }
        if app.settings.snippets.count >= 100 {
            snippetError = "The snippet list is full (100 snippets). Remove one first."
            return
        }
        _ = app.settings.mergeSnippets([SnippetEntry(trigger: t, expansion: e)])
        snippetError = nil
        newTrigger = ""; newExpansion = ""
    }

    // MARK: Microphone

    private var microphone: some View {
        Section("Microphone") {
            ForEach(Array(app.settings.microphones.enumerated()), id: \.element) { i, m in
                HStack {
                    Text("\(i + 1).").foregroundStyle(.secondary).monospacedDigit()
                    Text(app.name(of: m))
                    Spacer()
                    if i > 0 {
                        Button { app.settings.microphones.swapAt(i, i - 1) } label: { Image(systemName: "arrow.up") }.buttonStyle(.borderless).help("Move up").accessibilityLabel("Move up")
                    }
                    if app.settings.microphones.count > 1 {
                        Button { app.settings.microphones.remove(at: i) } label: { Image(systemName: "xmark") }.buttonStyle(.borderless).help("Remove").accessibilityLabel("Remove")
                    }
                }
            }
            HStack {
                Text("Uses the first connected microphone in this list. The Mac's own starts fastest; earbuds can miss your first word.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Menu("Add") {
                    ForEach(choices, id: \.0) { c in Button(c.1) { app.settings.microphones.append(c.0) } }
                }.fixedSize().disabled(choices.isEmpty)
            }
            Row("Full microphone volume", "Turns the Mac's own microphone all the way up while it listens, and puts it back afterwards.") { Toggle("Full microphone volume", isOn: $app.settings.fullVolume) }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Test microphone")
                    Spacer()
                    if app.isTesting { Meter(level: app.micTestLevel ?? 0) }
                    Button(app.isTesting ? "Stop" : "Start") { app.toggleTest() }
                }
                if let t = app.testText {
                    Text(t.isEmpty ? "Say something, or whisper it." : t).foregroundStyle(t.isEmpty ? .secondary : .primary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
    private var recordings: some View {
        Section("Recordings") {
            Row("Keep recordings", "Saves the sound of every dictation on this Mac only, so that you can play it and your corrections have something to teach with. About 1 MB a minute.") {
                Toggle("Keep recordings", isOn: $app.settings.keepRecordings)
            }
            if app.settings.keepRecordings || app.settings.rawAudio || app.voiceUsage.count + app.voiceUsage.corrected > 0 {
                Row("Space for recordings", app.voiceSummary) {
                    HStack {
                        if app.voiceUsage.count > 0 { Button("Show in Finder") { NSWorkspace.shared.open(app.voiceUsage.count > app.voiceUsage.raw ? app.voices.folder : app.voices.rawFolder) } }
                        Picker("Space for recordings", selection: $app.settings.recordingsGB) { Text("1 GB").tag(1); Text("5 GB").tag(5); Text("20 GB").tag(20) }.fixedSize()
                    }
                }
            }
            if app.voiceUsage.count + app.voiceUsage.corrected > 0 {
                Row("Delete recordings", "Deletes every saved sound for good. The texts in your history and your dictionary stay.") {
                    Button("Delete all…", role: .destructive) { deletingVoices = true }
                }
                .confirmationDialog("Delete all recordings?", isPresented: $deletingVoices) {
                    Button("Delete all recordings", role: .destructive) { app.deleteRecordings() }
                } message: { Text("Every saved sound is deleted, also the ones you corrected. Whisper Ultra can no longer learn from them. This cannot be undone.") }
            }
        }
    }
    private var choices: [(String, String)] {
        ([Settings.builtInMic, Settings.systemDefaultMic].map { ($0, app.name(of: $0)) } + app.microphones.map { ($0.uid, $0.name) }).filter { !app.settings.microphones.contains($0.0) }
    }

    // MARK: Advanced

    @ViewBuilder private var advancedSections: some View {
        Section("Recognition") {
            Row("Smart self-corrections & stutters", "Fixes spoken corrections: “Meet at 3, wait no, 4” becomes “Meet at 4”. “Scratch that” takes back the last sentence. Also removes accidental repeated words.") { Toggle("Smart self-corrections & stutters", isOn: $app.settings.smartEdits) }
            Row("Screen context & cursor spacing", "Reads words on screen to spell names right, and adjusts spacing and capitals at your cursor.") { Toggle("Screen context & cursor spacing", isOn: $app.settings.contextAware) }
            Row("Learn from your corrections", "When you fix a misheard word in the text you dictated, or in the history, Whisper Ultra remembers it. It looks only at the box it typed into, for a few minutes.") { Toggle("Learn from your corrections", isOn: $app.settings.autoLearn) }
            Row("Translate to English", Cleanup.problem ?? "Speak another language and get English text. Adds a second or two.") {
                Toggle("Translate to English", isOn: $app.settings.translate).disabled(Cleanup.problem != nil)
            }
            Row("Silence filtering", "Doesn't type stray words from background noise. They stay in the history, in case they were yours.") { Toggle("Silence filtering", isOn: $app.settings.silenceFilter) }
            Row("Remove filler words", "Leaves out “um” and “uh”.") { Toggle("Remove filler words", isOn: $app.settings.removeFillers) }
            Row("Numbers as digits", "Writes 25 instead of twenty five. Numbers below ten stay words, times become 6:30.") { Toggle("Numbers as digits", isOn: $app.settings.digits) }
            Row("Automatic lists", "“Grocery list, milk, eggs, and bread” becomes a list with bullets. “One, … Two, …” becomes a numbered one.") { Toggle("Automatic lists", isOn: $app.settings.lists) }
            Row("Space after the text", "So the next dictation doesn't stick to this one.") { Toggle("Space after the text", isOn: $app.settings.trailingSpace) }
        }
        Section("Cleanup") {
            Row("Correction cue", "Extra phrase to take back your last sentence, like “scratch that”.") {
                TextField("Correction cue", text: $app.settings.correctionCue, prompt: Text("Not set")).frame(width: 160).multilineTextAlignment(.trailing)
            }
            VStack(alignment: .leading, spacing: 6) {
                Row("Cleanup instructions", "Empty means the built-in ones: fix punctuation, numbers, lists and spoken corrections.") { EmptyView() }
                TextField("Cleanup instructions", text: $app.settings.cleanupInstructions, prompt: Text("Your own instructions"), axis: .vertical).lineLimit(2...6).labelsHidden().textFieldStyle(.roundedBorder)
            }
        }
        Section("Models") {
            ForEach(SpeechModel.allCases, id: \.self) { modelRow($0) }
            Row("Streaming transcription", "Transcribes while you speak. The live preview needs it.") { Toggle("Streaming transcription", isOn: $app.settings.streaming) }
            Row("Hardware", app.settings.hardware == .gpu
                ? "GPU uses more memory than Auto (which runs on the Mac's AI chip at ~110 MB)."
                : "Auto uses the Mac's AI chip: the fastest, lowest memory (~110 MB), and leaves the rest of the Mac free.") {
                Picker("Hardware", selection: $app.settings.hardware) { Text("Auto").tag(Hardware.auto); Text("GPU").tag(Hardware.gpu); Text("CPU").tag(Hardware.cpu) }.fixedSize()
            }
            Row("Unload model", "Cohere 2.0 Nano holds about 110 MB. After a quiet time it is let go. When you press the key it comes back within about a second, while you already talk.") {
                Picker("Unload model", selection: $app.settings.unloadAfterMinutes) {
                    Text("Never").tag(0); Text("After 5 minutes").tag(5); Text("After 15 minutes").tag(15); Text("After 1 hour").tag(60)
                }.fixedSize()
            }
        }
        Section("App") {
            Row("Keep microphone ready", "Stays on this long after a dictation, so the next one also gets the 0.4 seconds before you press. After a longer break, talk when the bars light up. The orange dot shows meanwhile.") {
                Picker("Keep microphone ready", selection: $app.settings.keepMicReady) {
                    Text("Off").tag(0.0); Text("15 seconds").tag(15.0); Text("45 seconds").tag(45.0); Text("2 minutes").tag(120.0); Text("5 minutes").tag(300.0); Text("Always").tag(-1.0)
                }.fixedSize()
            }
            Row("Show the bars at the") {
                Picker("Position", selection: $app.settings.overlayPosition) { Text("Bottom").tag(OverlayPosition.bottom); Text("Top").tag(OverlayPosition.top) }.fixedSize()
            }
            Row("Open at login") { Toggle("Open at login", isOn: $app.settings.openAtLogin) }
            Row("Import from Wispr Flow", app.importNote ?? "Pulls any new dictionary words and snippets from Wispr Flow (read-only).") {
                Button("Import now") { app.importWisprNow() }
            }
            Row("Log", "Times and errors only, never your words.") { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Log.url]) } }
        }
    }
    private func modelRow(_ m: SpeechModel) -> some View {
        let used = app.settings.model == m, here = SpeechEngine.isDownloaded(m)
        return Row(m.label, m.summary) {
            HStack {
                if used, case .downloading(let p) = app.modelState { ProgressView(value: p).frame(width: 90) }
                else if used { Text("In use").foregroundStyle(.secondary) }
                else {
                    if here { Button("Delete") { confirmDelete = m } }
                    Button(here ? "Use" : "Download and use") { app.settings.model = m }
                }
            }.id(refresh)
        }
    }
}

struct Meter: View {
    let level: Float
    var body: some View {
        GeometryReader { g in
            Capsule().fill(.quaternary).overlay(alignment: .leading) { Capsule().fill(.primary.opacity(0.7)).frame(width: g.size.width * CGFloat(level)) }
        }.frame(width: 110, height: 5)
    }
}

/// What still has to happen before the key works. Gone as soon as everything is fine.
struct SetupSection: View {
    let app: AppState
    var body: some View {
        Section {
            if app.micAllowed != .authorized {
                step("Allow the microphone", "So Whisper Ultra can hear you.", app.micAllowed == .notDetermined ? "Allow" : "Open Settings") { app.askForMicrophone() }
            }
            if !app.keyAllowed {
                step("Allow the keyboard", "So \(app.settings.shortcutKey.short) works in every app and the text lands where you type. In the list that opens, switch Whisper Ultra on. If it is already on but this step stays, remove it with − and press this button again.", "Open Settings") { app.askForKeyboard() }
            }
            if app.formerRunning {
                step("Replace Murmur", "That is this app under its old name. Both use the same key, so both would type at once. Your settings and history are already here. Murmur is closed and moved to the Bin.", "Replace") { app.replaceFormer() }
            }
            if app.handyRunning {
                step("Close Handy", "It uses the same key, so both would type at once. To keep it closed after a restart, turn off “Launch on Startup” in Handy's own settings.", "Quit Handy") { app.quitHandy() }
            }
            if case .failed(let why) = app.modelState {
                step("The speech model is not working", why, "Try Again") { app.engine.prepare(app.settings) }
            }
        } header: { Text("To do") }
    }
    private func step(_ title: String, _ note: String, _ button: String, _ go: @escaping () -> Void) -> some View {
        Row(title, note) { Button(button, action: go).buttonStyle(.borderedProminent) }
    }
}

struct MainView: View {
    let app: AppState
    var body: some View {
        VStack(spacing: 6) {
            VersionLine(check: app.version)
            TabView {
                Tab("Settings", systemImage: "slider.horizontal.3") { SettingsView(app: app) }
                Tab("History", systemImage: "clock") { HistoryView(app: app) }
            }
        }.frame(minWidth: 560, idealWidth: 620, minHeight: 480, idealHeight: 720)
    }
}

/// Puts words next to each other and wraps them.
struct Flow: Layout {
    var spacing: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { run(proposal.width ?? 500, subviews).0 }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, run(b.width, subviews).1) { v.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: ProposedViewSize(width: b.width, height: nil)) }
    }
    private func run(_ width: CGFloat, _ views: Subviews) -> (CGSize, [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, at: [CGPoint] = []
        for v in views {
            let s = v.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + s.width > width { x = 0; y += row + spacing; row = 0 }
            at.append(CGPoint(x: x, y: y)); x += s.width + spacing; row = max(row, s.height)
        }
        return (CGSize(width: width, height: y + row), at)
    }
}
