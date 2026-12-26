import WhisperUltraKit
import SwiftUI

struct HistoryView: View {
    let app: AppState
    @Kept private var clearing = false
    @Kept private var deleting: UUID?
    var body: some View {
        if app.history.isEmpty {
            ContentUnavailableView("Nothing yet", systemImage: "waveform", description: Text("Hold \(app.settings.shortcutKey.short) and speak. Your last \(app.settings.historyLimit) texts stay here, on this Mac only."))
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text("Did it hear you wrong? Fix it where you dictated it, or type what you meant in the box under it. Whisper Ultra learns names and terms from both.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.bottom, 6)
                    ForEach(app.history) { h in
                        HistoryRow(app: app, item: h) { deleting = h.id }
                        Divider()
                    }
                    Button("Clear history…", role: .destructive) { clearing = true }.buttonStyle(.link).padding(.vertical, 14)
                }.padding(.horizontal, 20).padding(.vertical, 14)
            }
            .confirmationDialog("Clear the history?", isPresented: $clearing) {
                Button("Clear the list, keep the recordings") { app.clearHistory(recordings: false) }
                Button("Delete everything", role: .destructive) { app.clearHistory(recordings: true) }
            } message: { Text("“Delete everything” also deletes every recording and correction. Your dictionary stays.") }
            .confirmationDialog("Delete this one?", isPresented: .init(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
                Button("Delete", role: .destructive) { if let id = deleting { app.delete(id) }; deleting = nil }
            } message: { Text("The text, its recording and your correction are deleted.") }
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
                    if item.text.isEmpty { Text("No words heard").foregroundStyle(.secondary) }
                    else { Text(item.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                    if let all = item.heard { Text("You said: " + all).font(.callout).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                    Text(item.date.formatted(.relative(presentation: .named)) + (note.map { " · " + $0 } ?? "")).font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    if item.voice == true {
                        let on = app.playing == item.id
                        Button { app.togglePlay(item.id) } label: { Image(systemName: on ? "stop.fill" : "play.fill").frame(width: 12) }
                            .help(on ? "Stop" : "Play the recording").accessibilityLabel(on ? "Stop" : "Play the recording")
                    }
                    if app.canPutBack(item) {
                        Button("That was me") { app.thatWasMe(item.id) }.disabled(app.puttingBack.contains(item.id))
                            .help("Puts back what was left out and copies the whole text. If yours is the only voice in it and it's quiet around you, Whisper Ultra learns from it too.")
                    }
                    if !item.text.isEmpty { Button(copied ? "Copied" : "Copy") { app.paster.copy(item.text); copied = true } }
                    Button { onDelete() } label: { Image(systemName: "trash") }.buttonStyle(.borderless).foregroundStyle(.secondary).help("Delete").accessibilityLabel("Delete")
                }
            }
            HStack(spacing: 8) {
                TextField("What did you mean to say?", text: $meant, prompt: Text("What did you mean to say?"), axis: .vertical)
                    .labelsHidden().lineLimit(1...8).textFieldStyle(.roundedBorder).focused($typing)
                    .onSubmit { app.commit(item.id) }
                if meant.isEmpty, !item.text.isEmpty {
                    Button("Start from the text") { meant = item.text; typing = true }.buttonStyle(.link).font(.callout)
                        .help("Puts the text above into the box, so you only change what is wrong")
                }
            }
            if let line { HStack(spacing: 8) {
                Text(line).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if item.learned?.isEmpty == false { Button("Undo") { app.undoLearned(item.id) }.buttonStyle(.link) }
            }.font(.callout) }
        }
        .padding(.vertical, 12)
        .onChange(of: item.meant) { if !typing, app.drafts[item.id] == nil { meant = item.meant ?? "" } }
        .onChange(of: meant) { app.draft(item.id, meant) }
        .onChange(of: typing) { if !typing { app.commit(item.id) } }
        .onDisappear { app.commit(item.id) }
    }
    private var note: String? { item.text.isEmpty && item.note == "No words heard" ? nil : item.note }
    private var line: String? {
        let from = item.fromEdit == true ? "Taken from your edit. " : ""
        return (app.fixed[item.id] ?? item.learned.flatMap { $0.isEmpty ? nil : AppState.describe($0) }).map { from + $0 } ?? (from.isEmpty ? nil : from + "Saved.")
    }
}
