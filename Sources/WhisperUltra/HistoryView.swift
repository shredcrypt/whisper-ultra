import WhisperUltraKit
import SwiftUI

struct HistoryView: View {
    let app: AppState
    @Kept private var clearing = false
    @Kept private var deleting: UUID?
    var body: some View {
        if app.history.isEmpty {
            ContentUnavailableView(L("Nothing yet"), systemImage: "waveform", description: Text(L("Hold {1} and speak. Your last {2} texts stay here, on this Mac only.", app.settings.shortcutKey.short, app.settings.historyLimit)))
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text(Learning.knows(language: app.settings.language) ? L("Did it hear you wrong? Fix it where you dictated it, or type what you meant in the box under it. Whisper Ultra learns names and terms from both.") : L("Did it hear you wrong? Type what you meant in the box under it to keep it with the recording. Learning by itself works in English and Chinese, so add names in this language to the dictionary in Settings."))
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.bottom, 6)
                    ForEach(app.history) { h in
                        HistoryRow(app: app, item: h) { deleting = h.id }
                        Divider()
                    }
                    Button(L("Clear history…"), role: .destructive) { clearing = true }.buttonStyle(.link).padding(.vertical, 14)
                }.padding(.horizontal, 20).padding(.vertical, 14)
            }
            .confirmationDialog(L("Clear the history?"), isPresented: $clearing) {
                Button(L("Clear the list, keep the recordings")) { app.clearHistory(recordings: false) }
                Button(L("Delete everything"), role: .destructive) { app.clearHistory(recordings: true) }
            } message: { Text(L("“Delete everything” also deletes every recording and correction. Your dictionary stays.")) }
            .confirmationDialog(L("Delete this one?"), isPresented: .init(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
                Button(L("Delete"), role: .destructive) { if let id = deleting { app.delete(id) }; deleting = nil }
            } message: { Text(L("The text, its recording and your correction are deleted.")) }
        }
    }
}

struct HistoryRow: View {
    let app: AppState, item: HistoryItem
    let onDelete: () -> Void
    @Kept private var meant: String
    @Kept private var copied = false
    @FocusState private var typing: Bool
    init(app: AppState, item: HistoryItem, onDelete: @escaping () -> Void) {
        self.app = app; self.item = item; self.onDelete = onDelete
        _meant = State(initialValue: app.drafts[item.id] ?? item.meant ?? "")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    if item.text.isEmpty { Text(L("No words heard")).foregroundStyle(.secondary) }
                    else { Text(item.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                    if let all = item.heard { Text(L("You said: {1}", all)).font(.callout).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                    Text(item.date.formatted(Date.RelativeFormatStyle(presentation: .named, locale: AppLanguage.locale)) + (note.map { " · " + $0 } ?? "")).font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    if item.voice == true {
                        let on = app.playing == item.id
                        Button { app.togglePlay(item.id) } label: { Image(systemName: on ? "stop.fill" : "play.fill").frame(width: 12) }
                            .help(on ? L("Stop") : L("Play the recording")).accessibilityLabel(on ? L("Stop") : L("Play the recording"))
                        Button { app.revealRecording(item.id) } label: { Image(systemName: "folder").frame(width: 12) }
                            .help(L("Show in Finder")).accessibilityLabel(L("Show in Finder"))
                    }
                    if app.canPutBack(item) {
                        Button(L("That was me")) { app.thatWasMe(item.id) }.disabled(app.puttingBack.contains(item.id))
                            .help(L("Puts back what was left out and copies the whole text. If yours is the only voice in it and it's quiet around you, Whisper Ultra learns from it too."))
                    }
                    if !item.text.isEmpty { Button(copied ? L("Copied") : L("Copy")) { app.paster.copy(item.text); copied = true } }
                    Button { onDelete() } label: { Image(systemName: "trash") }.buttonStyle(.borderless).foregroundStyle(.secondary).help(L("Delete")).accessibilityLabel(L("Delete"))
                }
            }
            HStack(spacing: 8) {
                TextField(L("What did you mean to say?"), text: $meant, prompt: Text(L("What did you mean to say?")), axis: .vertical)
                    .labelsHidden().lineLimit(1...8).textFieldStyle(.roundedBorder).focused($typing)
                    .onSubmit { app.commit(item.id) }
                if meant.isEmpty, !item.text.isEmpty {
                    Button(L("Start from the text")) { meant = item.text; typing = true }.buttonStyle(.link).font(.callout)
                        .help(L("Puts the text above into the box, so you only change what is wrong"))
                }
            }
            if let line { HStack(spacing: 8) {
                Text(line).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if item.learned?.isEmpty == false { Button(L("Undo")) { app.undoLearned(item.id) }.buttonStyle(.link) }
            }.font(.callout) }
        }
        .padding(.vertical, 12)
        .onChange(of: item.meant) { if !typing, app.drafts[item.id] == nil { meant = item.meant ?? "" } }
        .onChange(of: meant) { app.draft(item.id, meant) }
        .onChange(of: typing) { if !typing { app.commit(item.id) } }
        .onDisappear { app.commit(item.id) }
    }
    private var note: String? { item.text.isEmpty && item.note == "No words heard" ? nil : item.note.map { shownNote($0) } }
    private var line: String? {
        let from = item.fromEdit == true ? L("Taken from your edit.") + sentenceGap : ""
        return (app.fixed[item.id] ?? item.learned.flatMap { $0.isEmpty ? nil : AppState.describe($0) }).map { from + $0 } ?? (from.isEmpty ? nil : from + L("Saved."))
    }
}
