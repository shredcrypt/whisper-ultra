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
    @Kept private var wordsError: String?
    @Kept private var choosingLanguages = false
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
        ("ar", "Arabic"), ("ja", "Japanese"), ("zh-hant", "Chinese (Traditional)"), ("zh", "Chinese (Simplified)"), ("vi", "Vietnamese"), ("ko", "Korean"),
        ("sv", "Swedish"), ("da", "Danish"), ("fi", "Finnish"), ("cs", "Czech"), ("sk", "Slovak"), ("hu", "Hungarian"),
        ("ro", "Romanian"), ("bg", "Bulgarian"), ("hr", "Croatian"), ("sl", "Slovenian"), ("et", "Estonian"),
        ("lv", "Latvian"), ("lt", "Lithuanian"), ("mt", "Maltese"), ("ru", "Russian"), ("uk", "Ukrainian")
    ]

    var body: some View {
        Form {
            if !app.isReady || app.handyRunning || app.formerRunning || isFailed || isDownloading || app.modelHeavy { SetupSection(app: app) }
            Section(L("Transcription")) {
                Row(L("Transcribe with"), L("Your voice never leaves this Mac.")) { Text(L("This Mac")).foregroundStyle(.secondary) }
                Row(L("Language you speak")) {
                    Picker(L("Language you speak"), selection: $app.settings.language) { ForEach(Self.languages, id: \.0) { Text(L($0.1)).tag($0.0) } }.fixedSize()
                }
                if app.settings.model == .cohere2Nano { spokenLanguages }
                if !app.settings.model.supports(language: app.settings.language) {
                    let rec: SpeechModel = SpeechModel.cohere2Nano.supports(language: app.settings.language) ? .cohere2Nano : .v3
                    Row(L("{1} doesn't support this language", app.settings.model.label), L("{1} supports it on this Mac.", rec.label)) {
                        Button(SpeechEngine.isDownloaded(rec) ? L("Use {1}", rec.label) : L("Download {1}", rec.label)) { app.settings.model = rec }
                    }
                }
                OwnVoiceRow(app: app)
                Row(L("Live preview"), app.settings.streaming ? L("Shows your words while you speak. A dotted line marks a word it is unsure about.") : L("Turn on Streaming transcription in Advanced to use live preview.")) {
                    Toggle(L("Live preview"), isOn: $app.settings.livePreview)
                        .disabled(!app.settings.streaming)
                }
                dictionary
                snippetsSection
                Row(L("Clean up transcripts"), Cleanup.problem ?? L("Off by default. Apple's text model on this Mac tidies the text, which adds a second or two.")) {
                    Toggle(L("Clean up transcripts"), isOn: $app.settings.cleanup).disabled(Cleanup.problem != nil)
                }
                Row(L("Raw audio"), L("Paste the recording as a sound file instead of turning it into text. The files count towards the space for recordings.")) { Toggle(L("Raw audio"), isOn: $app.settings.rawAudio) }
            }
            Section(L("Shortcut")) {
                Row(L("Key")) {
                    Picker(L("Key"), selection: $app.settings.shortcutKey) { ForEach(ShortcutKey.allCases, id: \.self) { Text($0.label).tag($0) } }.fixedSize()
                }
                Row(L("Dictation shortcut"), hint) {
                    Picker(L("Dictation shortcut"), selection: $app.settings.shortcutMode) {
                        Text(L("Auto")).tag(ShortcutMode.auto); Text(L("Hold")).tag(ShortcutMode.hold); Text(L("Toggle")).tag(ShortcutMode.toggle)
                    }.pickerStyle(.segmented).fixedSize()
                }
            }
            microphone
            recordings
            Section {
                Button { advanced.toggle() } label: {
                    HStack { Text(L("Advanced")); Spacer(); Image(systemName: "chevron.right").rotationEffect(.degrees(advanced ? 90 : 0)).foregroundStyle(.secondary) }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityValue(advanced ? L("Open") : L("Closed"))
            }
            if advanced { advancedSections }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .confirmationDialog(L("Delete {1}?", confirmDelete?.label ?? ""), isPresented: .init(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button(L("Delete"), role: .destructive) { if let m = confirmDelete { try? SpeechEngine.delete(m); confirmDelete = nil; refresh += 1 } }
        } message: { Text(L("It can be downloaded again at any time.")) }
        .overlay(alignment: .bottom) {
            if app.saveFailed { Text(L("Your settings could not be saved. Check that the Mac has free space.")).padding(10).background(.bar, in: Capsule()).padding() }
        }
    }
    @Kept private var refresh = 0
    private var isDownloading: Bool { if case .downloading = app.modelState { true } else { false } }
    private var isFailed: Bool { if case .failed = app.modelState { true } else { false } }
    private var hint: String {
        switch app.settings.shortcutMode {
        case .auto: L("Hold to talk, or tap to start and tap again to finish. Escape cancels.")
        case .hold: L("Records while you hold the key. Escape cancels.")
        case .toggle: L("Tap to start, tap again to finish. Escape cancels.")
        }
    }

    // MARK: Languages

    /// For somebody who speaks more than one: "Automatic" chooses between these only.
    private var spokenLanguages: some View {
        let on = app.settings.languages
        return Row(L("Languages you switch between"), !on.isEmpty && app.settings.language != "auto"
            ? L("Not used now. Set “Language you speak” to Automatic to use them.")
            : L("Speak more than one? Tick them, and it won't take you for any other.")) {
            Button(on.isEmpty ? L("Choose…") : Self.spoken.filter { on.contains($0.0) }.map { L($0.1) }.joined(separator: L(", "))) { choosingLanguages = true }
                .popover(isPresented: $choosingLanguages) { languageTicks }
        }
    }
    private static let spoken = languages.filter { $0.0 != "auto" && SpeechModel.cohere2Nano.supports(language: $0.0) }
    var languageTicks: some View {
        LazyVGrid(columns: [GridItem(.fixed(170), alignment: .leading), GridItem(.fixed(170), alignment: .leading)], alignment: .leading, spacing: 8) {
            ForEach(Self.spoken, id: \.0) { l in
                Toggle(L(l.1), isOn: .init(get: { app.settings.languages.contains(l.0) }, set: { app.settings.speak(l.0, $0) })).toggleStyle(.checkbox)
            }
        }
        .padding(16)
    }

    // MARK: Dictionary

    private var dictionary: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Your dictionary"))
                Text(L("Names and terms to spell your way. Click a word to add how it gets misheard.") + (([app.settings.language] + app.settings.among).contains { $0.hasPrefix("zh") } ? sentenceGap + L("Chinese names with two characters need that, because too many words sound like them. Fixing one in your text does it too.") : "")).font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                TextField(L("Add words"), text: $newWords, prompt: Text(L("Add words, separated by commas"))).textFieldStyle(.roundedBorder).labelsHidden().onSubmit(addWords).onChange(of: newWords) { if !Settings.typedWords(newWords).contains(where: { $0.count > 50 }) { wordsError = nil } }
                Button(L("Add"), action: addWords).disabled(newWords.trimmingCharacters(in: .whitespaces).isEmpty || app.settings.dictionary.count >= 100)
            }
            if let wordsError { Text(wordsError).font(.callout).foregroundStyle(.orange) }
            let full = app.settings.dictionary.count >= 100 ? L("The dictionary is full (100 words). Remove one to add another.") : nil
            if full != nil || app.skippedNote != nil { Text([app.skippedNote, full].compactMap { $0 }.joined(separator: sentenceGap)).font(.callout).foregroundStyle(.secondary) }
            Flow(spacing: 6) {
                ForEach(app.settings.dictionary) { e in
                    HStack(spacing: 5) {
                        Button { if let old = app.settings.dictionary.first(where: { $0.id == aliasFor }) { saveAlias(old) }; alias = ""; aliasFor = e.id } label: {
                            Text(e.term) + Text(e.aliases.isEmpty ? "" : "  ← " + e.aliases.joined(separator: ", ")).foregroundStyle(.secondary)
                        }.buttonStyle(.plain).lineLimit(1)
                        Button { app.settings.dictionary.removeAll { $0.id == e.id } } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)) }
                            .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(L("Remove {1}", e.term)).help(L("Remove {1}", e.term))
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
            Text(L("When it writes…")).font(.headline)
            ForEach(e.aliases, id: \.self) { a in
                HStack { Text(a); Spacer(); Button(L("Remove")) { edit(e) { $0.aliases.removeAll { $0 == a } } }.buttonStyle(.link) }
            }
            if e.aliases.count < 8 {
                TextField(L("Misspelling"), text: $alias).textFieldStyle(.roundedBorder).onSubmit { saveAlias(e) }
            }
            Text(L("…it is changed to “{1}”.", e.term)).foregroundStyle(.secondary)
        }.padding(14).frame(width: 260)
    }
    private func saveAlias(_ e: DictionaryEntry) {
        let typed = Settings.typedWords(alias); alias = ""
        edit(e) { w in for a in typed where w.aliases.count < 8 && !w.aliases.contains(where: { $0.caseInsensitiveCompare(a) == .orderedSame }) { w.aliases.append(a) } }
    }
    private func edit(_ e: DictionaryEntry, _ f: (inout DictionaryEntry) -> Void) {
        if let i = app.settings.dictionary.firstIndex(where: { $0.id == e.id }) { f(&app.settings.dictionary[i]) }
    }
    private func addWords() {
        // What did not go in stays in the box, with the reason under it.
        let left = app.settings.addTyped(newWords)
        newWords = (left.tooLong + left.noRoom).joined(separator: L(", "))
        wordsError = left.tooLong.isEmpty ? nil : L("Too long for one word (at most 50 letters). Put a comma between words.")
    }

    // MARK: Voice snippets

    private var snippetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Voice snippets"))
                Text(L("Say a short phrase to insert longer text. It also works inside a sentence, so pick words you don't say otherwise, like “insert my email”.")).font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                TextField(L("Trigger"), text: $newTrigger, prompt: Text(L("When you say…"))).textFieldStyle(.roundedBorder).labelsHidden().frame(maxWidth: 165)
                    .onChange(of: newTrigger) { snippetError = nil }
                TextField(L("Expansion"), text: $newExpansion, prompt: Text(L("Type this instead…"))).textFieldStyle(.roundedBorder).labelsHidden().onSubmit(addSnippet)
                    .onChange(of: newExpansion) { snippetError = nil }
                Button(L("Add"), action: addSnippet).disabled(newTrigger.trimmingCharacters(in: .whitespaces).isEmpty || newExpansion.trimmingCharacters(in: .whitespaces).isEmpty || app.settings.snippets.count >= 100)
            }
            if let snippetError {
                Text(snippetError).font(.callout).foregroundStyle(.orange)
            }
            if app.settings.snippets.count >= 100 {
                Text(L("The snippet list is full (100 snippets). Remove one to add another.")).font(.callout).foregroundStyle(.secondary)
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
                            }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(L("Remove snippet {1}", s.trigger))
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
        if t.count > 80 { snippetError = L("Trigger must be 80 characters or fewer."); return }
        if e.count > 500 { snippetError = L("Expansion must be 500 characters or fewer ({1}/500).", e.count); return }
        if app.settings.snippets.contains(where: { $0.id == t.lowercased() }) {
            snippetError = L("A snippet for “{1}” already exists.", t)
            return
        }
        if app.settings.snippets.count >= 100 {
            snippetError = L("The snippet list is full (100 snippets). Remove one first.")
            return
        }
        _ = app.settings.mergeSnippets([SnippetEntry(trigger: t, expansion: e)])
        snippetError = nil
        newTrigger = ""; newExpansion = ""
    }

    // MARK: Microphone

    private var microphone: some View {
        Section(L("Microphone")) {
            ForEach(Array(app.settings.microphones.enumerated()), id: \.element) { i, m in
                HStack {
                    Text("\(i + 1).").foregroundStyle(.secondary).monospacedDigit()
                    Text(app.name(of: m))
                    Spacer()
                    if i > 0 {
                        Button { app.settings.microphones.swapAt(i, i - 1) } label: { Image(systemName: "arrow.up") }.buttonStyle(.borderless).help(L("Move up")).accessibilityLabel(L("Move up"))
                    }
                    if app.settings.microphones.count > 1 {
                        Button { app.settings.microphones.remove(at: i) } label: { Image(systemName: "xmark") }.buttonStyle(.borderless).help(L("Remove")).accessibilityLabel(L("Remove"))
                    }
                }
            }
            HStack {
                Text(L("Uses the first connected microphone in this list. The Mac's own starts fastest; earbuds can miss your first word.")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Menu(L("Add")) {
                    ForEach(choices, id: \.0) { c in Button(c.1) { app.settings.microphones.append(c.0) } }
                }.fixedSize().disabled(choices.isEmpty)
            }
            Row(L("Full microphone volume"), L("Turns the Mac's own microphone all the way up while it listens, and puts it back afterwards.")) { Toggle(L("Full microphone volume"), isOn: $app.settings.fullVolume) }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(L("Test microphone"))
                    Spacer()
                    if app.isTesting { Meter(level: app.micTestLevel ?? 0) }
                    Button(app.isTesting ? L("Stop") : L("Start")) { app.toggleTest() }
                }
                if let t = app.testText {
                    Text(t.isEmpty ? L("Say something, or whisper it.") : t).foregroundStyle(t.isEmpty ? .secondary : .primary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
    private var recordings: some View {
        Section(L("Recordings")) {
            Row(L("Keep recordings"), L("Saves the sound of every dictation on this Mac only, so that you can play it and your corrections have something to teach with. About 1 MB a minute.")) {
                Toggle(L("Keep recordings"), isOn: $app.settings.keepRecordings)
            }
            if app.settings.keepRecordings || app.settings.rawAudio || app.voiceUsage.count + app.voiceUsage.corrected > 0 {
                Row(L("Space for recordings"), app.voiceSummary) {
                    HStack {
                        if app.voiceUsage.count > 0 { Button(L("Show in Finder")) { NSWorkspace.shared.open(app.voiceUsage.count > app.voiceUsage.raw ? app.voices.folder : app.voices.rawFolder) } }
                        Picker(L("Space for recordings"), selection: $app.settings.recordingsGB) { Text(L("1 GB")).tag(1); Text(L("5 GB")).tag(5); Text(L("20 GB")).tag(20) }.fixedSize()
                    }
                }
            }
            if app.voiceUsage.count + app.voiceUsage.corrected > 0 {
                Row(L("Delete recordings"), L("Deletes every saved sound for good. The texts in your history and your dictionary stay.")) {
                    Button(L("Delete all…"), role: .destructive) { deletingVoices = true }
                }
                .confirmationDialog(L("Delete all recordings?"), isPresented: $deletingVoices) {
                    Button(L("Delete all recordings"), role: .destructive) { app.deleteRecordings() }
                } message: { Text(L("Every saved sound is deleted, also the ones you corrected. Whisper Ultra can no longer learn from them. This cannot be undone.")) }
            }
        }
    }
    private var choices: [(String, String)] {
        ([Settings.builtInMic, Settings.systemDefaultMic].map { ($0, app.name(of: $0)) } + app.microphones.map { ($0.uid, $0.name) }).filter { !app.settings.microphones.contains($0.0) }
    }

    // MARK: Advanced

    @ViewBuilder private var advancedSections: some View {
        Section(L("Recognition")) {
            Row(L("Smart self-corrections & stutters"), L("Fixes spoken corrections: “Meet at 3, wait no, 4” becomes “Meet at 4”. “Scratch that” takes back the last sentence. Also removes repeated words and false starts.")) { Toggle(L("Smart self-corrections & stutters"), isOn: $app.settings.smartEdits) }
            Row(L("Screen context & cursor spacing"), L("Reads words on screen to spell names right, and adjusts spacing and capitals at your cursor.")) { Toggle(L("Screen context & cursor spacing"), isOn: $app.settings.contextAware) }
            Row(L("Learn from your corrections"), L("When you fix a misheard word in the text you dictated, or in the history, Whisper Ultra remembers it (in English and Chinese). It looks only at the box it typed into, for a few minutes.")) { Toggle(L("Learn from your corrections"), isOn: $app.settings.autoLearn) }
            Row(L("Learn the words you use"), !app.settings.keepRecordings ? L("Needs “Keep recordings” above: it finds the words in those.")
                : L("Notices the names and unusual words you keep saying in English, and listens for them. The more you dictate, the more it knows. All of it on this Mac.")) {
                Toggle(L("Learn the words you use"), isOn: $app.settings.learnWords)
            }
            if app.settings.learnWords, !app.ownWords.isEmpty {
                Row(L("Your words: {1}", app.ownWords.count), app.ownWords.joined(separator: L(", "))) {
                    Menu(L("Forget…")) { ForEach(app.ownWords, id: \.self) { w in Button(w) { app.forgetWord(w) } } }.fixedSize()
                }
            }
            Row(L("Translate to English"), Cleanup.problem ?? L("Speak another language and get English text. Adds a second or two.")) {
                Toggle(L("Translate to English"), isOn: $app.settings.translate).disabled(Cleanup.problem != nil)
            }
            Row(L("Silence filtering"), L("Doesn't type stray words from background noise. They stay in the history, in case they were yours.")) { Toggle(L("Silence filtering"), isOn: $app.settings.silenceFilter) }
            Row(L("Remove filler words"), L("Leaves out “um” and “uh”, and “呃” in Chinese.")) { Toggle(L("Remove filler words"), isOn: $app.settings.removeFillers) }
            Row(L("Numbers as digits"), L("Writes 25 instead of twenty five. Numbers below ten stay words, times become 6:30.")) { Toggle(L("Numbers as digits"), isOn: $app.settings.digits) }
            Row(L("Automatic lists"), L("“Grocery list, milk, eggs, and bread” becomes a list with bullets. “One, … Two, …” becomes a numbered one.")) { Toggle(L("Automatic lists"), isOn: $app.settings.lists) }
            Row(L("Full stops and commas"), L("Without them, “Running late, sorry. See you at 6:30.” is typed as “Running late sorry See you at 6:30”. Question marks stay. Chat apps are Signal, WhatsApp, Telegram, Messages, Discord, LINE, WeChat and Viber.")) {
                Picker(L("Full stops and commas"), selection: $app.settings.marks) { Text(L("Everywhere")).tag(Marks.everywhere); Text(L("Not in chat apps")).tag(Marks.notInChats); Text(L("Nowhere")).tag(Marks.nowhere) }.fixedSize()
            }
            Row(L("Space after the text"), L("So the next dictation doesn't stick to this one.")) { Toggle(L("Space after the text"), isOn: $app.settings.trailingSpace) }
        }
        Section(L("Cleanup")) {
            Row(L("Correction cue"), L("Extra phrase to take back your last sentence, like “scratch that”.")) {
                TextField(L("Correction cue"), text: $app.settings.correctionCue, prompt: Text(L("Not set"))).frame(width: 160).multilineTextAlignment(.trailing)
            }
            VStack(alignment: .leading, spacing: 6) {
                Row(L("Cleanup instructions"), L("Empty means the built-in ones: fix punctuation, numbers, lists and spoken corrections.")) { EmptyView() }
                TextField(L("Cleanup instructions"), text: $app.settings.cleanupInstructions, prompt: Text(L("Your own instructions")), axis: .vertical).lineLimit(2...6).labelsHidden().textFieldStyle(.roundedBorder)
            }
        }
        Section(L("Models")) {
            ForEach(SpeechModel.allCases, id: \.self) { modelRow($0) }
            Row(L("Streaming transcription"), L("Transcribes while you speak. The live preview needs it.")) { Toggle(L("Streaming transcription"), isOn: $app.settings.streaming) }
            Row(L("Hardware"), app.settings.hardware == .gpu
                ? L("GPU uses more memory than Auto (which runs on the Mac's AI chip at ~110 MB).")
                : L("Auto uses the Mac's AI chip: the fastest, lowest memory (~110 MB), and leaves the rest of the Mac free.")) {
                Picker(L("Hardware"), selection: $app.settings.hardware) { Text(L("Auto")).tag(Hardware.auto); Text(L("GPU")).tag(Hardware.gpu); Text(L("CPU")).tag(Hardware.cpu) }.fixedSize()
            }
            Row(L("Unload model"), L("Cohere 2.0 Nano holds about 110 MB. Kept ready, the text is there at once every time. Let go after a quiet time, it has to start again when you press the key.")) {
                Picker(L("Unload model"), selection: $app.settings.unloadAfterMinutes) {
                    Text(L("Never")).tag(0); Text(L("After 5 minutes")).tag(5); Text(L("After 15 minutes")).tag(15); Text(L("After 1 hour")).tag(60)
                }.fixedSize()
            }
        }
        Section(L("App")) {
            Row(L("App language"), L("For these settings, the menu and the messages.")) {
                Picker(L("App language"), selection: $app.settings.appLanguage) {
                    Text(L("Same as the Mac")).tag(AppLanguage.auto); Text(verbatim: "English").tag(AppLanguage.en); Text(verbatim: "繁體中文").tag(AppLanguage.zhHant)
                }.fixedSize()
            }
            Row(L("Keep microphone ready"), L("Stays on this long after a dictation, so the next one also gets the 0.4 seconds before you press. After a longer break, talk when the bars light up. The orange dot shows meanwhile.")) {
                Picker(L("Keep microphone ready"), selection: $app.settings.keepMicReady) {
                    Text(L("Off")).tag(0.0); Text(L("15 seconds")).tag(15.0); Text(L("45 seconds")).tag(45.0); Text(L("2 minutes")).tag(120.0); Text(L("5 minutes")).tag(300.0); Text(L("Always")).tag(-1.0)
                }.fixedSize()
            }
            Row(L("Show the bars at the")) {
                Picker(L("Position"), selection: $app.settings.overlayPosition) { Text(L("Bottom")).tag(OverlayPosition.bottom); Text(L("Top")).tag(OverlayPosition.top) }.fixedSize()
            }
            Row(L("Open at login")) { Toggle(L("Open at login"), isOn: $app.settings.openAtLogin) }
            if VersionCheck.isRelease {
                Row(L("Update by itself"), L("Gets a new version when there is one and starts it while you're away from the Mac. Your words, settings and permissions stay.")) { Toggle(L("Update by itself"), isOn: $app.settings.updatesItself) }
            }
            Row(L("Import from Wispr Flow"), app.importNote ?? L("Pulls any new dictionary words and snippets from Wispr Flow (read-only).")) {
                Button(L("Import now")) { app.importWisprNow() }
            }
            Row(L("Log"), L("Times and errors only, never your words.")) { Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([Log.url]) } }
        }
    }
    private func modelRow(_ m: SpeechModel) -> some View {
        let used = app.settings.model == m, here = SpeechEngine.isDownloaded(m)
        return Row(m.label, m.summary) {
            HStack {
                if used, case .downloading(let p) = app.modelState { ProgressView(value: p).frame(width: 90) }
                else if used { Text(L("In use")).foregroundStyle(.secondary) }
                else {
                    if here { Button(L("Delete")) { confirmDelete = m } }
                    Button(here ? L("Use") : L("Download and use")) { app.settings.model = m }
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
                step(L("Allow the microphone"), L("So Whisper Ultra can hear you."), app.micAllowed == .notDetermined ? L("Allow") : L("Open Settings")) { app.askForMicrophone() }
            }
            if !app.keyAllowed {
                step(L("Allow the keyboard"), L("So {1} works in every app and the text lands where you type. In the list that opens, switch Whisper Ultra on. If it is already on but this step stays, remove it with − and press this button again.", app.settings.shortcutKey.short), L("Open Settings")) { app.askForKeyboard() }
            }
            if app.formerRunning {
                step(L("Replace Murmur"), L("That is this app under its old name. Both use the same key, so both would type at once. Your settings and history are already here. Murmur is closed and moved to the Bin."), L("Replace")) { app.replaceFormer() }
            }
            if app.handyRunning {
                step(L("Close Handy"), L("It uses the same key, so both would type at once. To keep it closed after a restart, turn off “Launch on Startup” in Handy's own settings."), L("Quit Handy")) { app.quitHandy() }
            }
            if case .downloading(let p) = app.modelState {
                Row(L("Downloading the speech model"), L("This happens only once and can take a few minutes. When it is done, hold {1}, say something and let go.", app.settings.shortcutKey.short)) { ProgressView(value: p).frame(width: 110) }
            }
            if app.modelHeavy {
                Row(L("Free some disk space"), L("The Mac's disk is nearly full, so the speech model starts slowly and takes about 2 GB of memory instead of 110 MB. With {1} GB free it goes back to normal by itself.", String(format: "%.0f", Disk.needed.rounded(.up)))) { EmptyView() }
            }
            if case .failed(let why) = app.modelState {
                step(L("The speech model is not working"), L(why), L("Try Again")) { app.engine.prepare(app.settings) }
            }
        } header: { Text(L("To do")) }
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
                Tab(L("Settings"), systemImage: "slider.horizontal.3") { SettingsView(app: app) }
                Tab(L("History"), systemImage: "clock") { HistoryView(app: app) }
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
