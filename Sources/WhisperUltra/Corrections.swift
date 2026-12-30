import AppKit
import AVFoundation
import WhisperUltraKit

/// The history's correction boxes: keeping what was typed, learning from it, and playing the recordings.
extension AppState {
    // MARK: What you meant

    /// Typed, not finished yet: written down after a short pause, learned from only when the box is left.
    func draft(_ id: UUID, _ text: String) {
        if drafts[id] == nil, let h = history.first(where: { $0.id == id }), text == h.meant ?? "" { return }     // put there by an edit, not typed
        drafts[id] = text
        fixed[id] = nil
        draftSave?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.storeDrafts() }
        draftSave = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: w)
    }
    private func storeDrafts() {
        var touched = false
        for (id, text) in drafts {
            guard let i = history.firstIndex(where: { $0.id == id }) else { continue }
            let t = Self.clean(text)
            if history[i].meant != t { history[i].meant = t; touched = true }
        }
        if touched { History.save(history) }
    }
    private static func clean(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
    func commitDrafts() { for id in Array(drafts.keys) { commit(id) } }
    /// The box was left, or Return was pressed.
    func commit(_ id: UUID) {
        guard let text = drafts.removeValue(forKey: id), let i = history.firstIndex(where: { $0.id == id }) else { return }
        let t = Self.clean(text)
        history[i].meant = t; history[i].fromEdit = nil
        // What an earlier version of this correction taught goes first; otherwise a slip of the finger would stay forever.
        forget(id)
        history[i].learned = t == nil ? [] : nil
        History.save(history)
        if t == nil {
            let note = voiceNote(history[i])
            voices.queue.async { [voices] in _ = voices.correct(note, meant: nil, full: nil) }
            fixed[id] = L("Correction removed.")
            countVoices()
        } else { learn(id) }
    }
    private func voiceNote(_ h: HistoryItem) -> VoiceNote {
        var n = VoiceNote(id: h.id, date: h.date, seconds: h.seconds, text: h.heard ?? h.text, raw: [], language: settings.language, model: settings.model.rawValue)
        n.others = h.others; n.guest = h.guest
        return n
    }
    private func forget(_ id: UUID) {
        guard let i = history.firstIndex(where: { $0.id == id }), let l = history[i].learned, !l.isEmpty else { return }
        var s = settings
        Learning.remove(l, from: &s)
        if s.dictionary != settings.dictionary { settings = s }
        history[i].learned = []
    }
    func undoLearned(_ id: UUID) {
        forget(id); History.save(history)
        fixed[id] = L("Saved. The dictionary is as it was before.")
    }
    /// The text was changed in the app it was typed into. Only what was heard wrong counts, not what was merely reworded.
    /// `early`: the cursor left the word he changed, but he may go on with the sentence. What is found then is learned at once; that nothing
    /// was found is only said when he is done.
    func edited(_ id: UUID, _ pasted: String, _ now: String, early: Bool = false) {
        guard handled[id] != now else { return }
        guard settings.autoLearn, drafts[id] == nil, let i = history.firstIndex(where: { $0.id == id }), history[i].guest != true, history[i].meant == nil || history[i].fromEdit == true else { return }
        let e = Learning.edit(pasted, now, terms: settings.dictionary.map(\.term))
        let back = takeBack(e, pasted, now)
        if e.meant == nil, e.words.isEmpty {
            if early { return }
            handled[id] = now
            guard history[i].fromEdit == true else {
                Log.write("dictionary: an edit in the text only reworded it")
                if Learning.reworded(pasted, now), saidAbout[id] == nil { saidAbout[id] = []; tell(L("That looks like rewording, so nothing was learned.")) }
                return
            }
            // Changed back again.
            forget(id); history[i].meant = nil; history[i].fromEdit = nil; history[i].learned = []; History.save(history)
            let note = voiceNote(history[i])
            voices.queue.async { [voices] in _ = voices.correct(note, meant: nil, full: nil) }
            fixed[id] = nil; countVoices()
            return
        }
        handled[id] = now
        forget(id)
        history[i].meant = e.meant ?? history[i].text; history[i].fromEdit = true; history[i].learned = nil
        fixed[id] = nil
        History.save(history)
        Log.write("dictionary: an edit in the text changed \(e.swaps.count) misheard and \(e.words.count) new word(s)")
        learn(id, edit: e, quiet: back)
    }
    /// "Pamance" was put back to what was really said: a rule Whisper Ultra made by itself was wrong, so it goes. Gives back the words this was said about.
    private func takeBack(_ e: Learning.Edit, _ pasted: String, _ now: String) -> Set<String> {
        var back = Set<String>()
        for i in history.indices {
            while let l = history[i].learned?.first(where: { Learning.undoes(e, $0, pasted, now) != nil }), let s = Learning.undoes(e, l, pasted, now) {
                var copy = settings
                Learning.remove([l], from: &copy)
                if copy.dictionary != settings.dictionary { settings = copy }
                history[i].learned?.removeAll { $0 == l }
                History.save(history)
                back.insert(s.meant); back.formUnion(e.swaps.map(\.meant).filter { s.meant.contains($0) || $0.contains(s.meant) })
                tell(L("“{1}” no longer becomes “{2}”.", s.meant, s.heard))
                Log.write("dictionary: took back a rule after an edit")
            }
        }
        return back
    }
    /// Saves the pair next to the recording and works out, in the background, what the dictionary can take from it.
    func learn(_ id: UUID, edit: Learning.Edit? = nil, quiet: Set<String> = []) {
        guard let h = history.first(where: { $0.id == id }), let meant = h.meant else { return }
        let fallback = voiceNote(h), s = settings, store = voices
        store.queue.async {
            let known = store.note(id) ?? fallback, others = store.notes().filter { $0.guest != true }
            let lesson = Learning.lesson(known, meant: meant, others: others, settings: s, edit: edit)
            let kept = store.correct(fallback, meant: meant, full: lesson.full.isEmpty ? meant : lesson.full) != nil
            DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.learned(id, meant, lesson, kept, edit: edit, quiet: quiet) } }
        }
    }
    private func learned(_ id: UUID, _ meant: String, _ lesson: Learning.Lesson, _ kept: Bool, edit: Learning.Edit?, quiet: Set<String>) {
        guard let i = history.firstIndex(where: { $0.id == id }), history[i].meant == meant, history[i].learned == nil else { return }
        guard kept else {
            fixed[id] = L("This could not be saved. Check that the Mac has free space.")
            Log.write("dictionary: a correction could not be saved")
            if edit != nil { tell(L("Your fix could not be saved. Check that the Mac has free space.")) }
            return
        }
        var got: [Learning.Learned] = [], full = false
        let guest = history[i].guest == true            // the names of somebody who only tried it don't belong in the dictionary
        if settings.autoLearn, !guest {
            var s = settings
            got = Learning.add(lesson.entries, to: &s)
            full = !lesson.entries.isEmpty && got.isEmpty && s.dictionary.count >= 100
            if !got.isEmpty { settings = s }
        }
        history[i].learned = got
        History.save(history)
        let waits = got.isEmpty && edit?.swaps.isEmpty == false && edit!.swaps.allSatisfy(\.everyday), stays = got.isEmpty && edit?.swaps.isEmpty == false && edit!.swaps.allSatisfy(\.stays)
        fixed[id] = guest ? L("Saved. Nothing was learned from it, because “Only my voice” was off.") : got.isEmpty ? (full ? L("Saved, but your dictionary is full, so nothing was added to it.") : waits ? L("Saved. These are everyday words, so they are only replaced once you fix them the same way again.") : stays ? L("Saved. These are everyday words, so other sentences stay as they are.") : L("Saved.")) : L("Saved. ") + Self.describe(got)
        if !got.isEmpty { Log.write("dictionary: learned \(got.count) from \(edit != nil ? "an edit in the text" : "a correction in the history")") }
        else if edit != nil { Log.write("dictionary: noted the edit, no rule made" + (full ? " (the dictionary is full)" : waits || stays ? " (everyday words)" : "")) }
        // He is looking at the other app, not at the history.
        if let edit {
            let noted = edit.swaps.filter { s in !quiet.contains(s.meant) && !got.contains { $0.term.caseInsensitiveCompare(s.meant) == .orderedSame || $0.aliases.contains { $0.localizedCaseInsensitiveContains(s.heard) } } }
            let news = got.map { Self.describe([$0]) } + (full ? [L("Your dictionary is full, so the new word was not added.")] : noted.prefix(2).map { L("Noted: “{1}”, not “{2}”.", $0.meant, $0.heard) + (waits ? sentenceGap + L("Fix it once more and it will be replaced from then on.") : stays ? sentenceGap + L("It is an everyday word, so other sentences stay as they are.") : "") })
            // He may go on fixing the same sentence: each thing is said once.
            let fresh = news.filter { !saidAbout[id, default: []].contains($0) }
            saidAbout[id, default: []].formUnion(news)
            if !fresh.isEmpty { tell(fresh.joined(separator: sentenceGap)) }
        }
        countVoices()
    }
    static func describe(_ l: [Learning.Learned]) -> String {
        l.map { $0.aliases.isEmpty ? L("Learned “{1}”.", $0.term) : L("Learned: “{1}” becomes “{2}”.", $0.aliases.joined(separator: L("”, “")), $0.term) }.joined(separator: sentenceGap)
    }

    // MARK: Recordings

    var voiceSummary: String {
        let u = voiceUsage
        guard u.count > 0 || u.corrected > 0 else { return L("Nothing saved yet.") + sentenceGap + L("When it is full, the oldest ones go first. Ones you corrected always stay.") }
        let size = Int64(u.bytes).formatted(.byteCount(style: .file).locale(AppLanguage.locale))
        return (u.raw > 0 ? L("{1} saved ({2} of them raw audio files), {3}, {4} corrected.", u.count, u.raw, size, u.corrected) : L("{1} saved, {2}, {3} corrected.", u.count, size, u.corrected))
            + sentenceGap + L("When it is full, the oldest ones go first. Ones you corrected always stay.")
    }
    func countVoices() {
        voices.usage { u in DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.voiceUsage = u } } }
    }
    func togglePlay(_ id: UUID) {
        if playing == id { stopPlaying(); return }
        stopPlaying()
        playing = id
        voices.queue.async { [voices] in
            let flacURL = voices.soundURL(for: id)
            var x = voices.sound(id) ?? []
            if !x.isEmpty {
                Loudness.normalise(&x)              // a whisper is played at speaking loudness
                // Loudness.normalise targets -20 dBFS for ASR; lift playback gently to ~-12 dBFS with soft limiting.
                for i in x.indices {
                    let v = x[i] * 2.2
                    let av = abs(v)
                    x[i] = av > 0.85 ? (v >= 0 ? 1 : -1) * (0.85 + 0.14 * tanh((av - 0.85) / 0.14)) : v
                }
            }
            let data = x.isEmpty ? nil : VoiceStore.wav(x), seconds = Double(x.count) / 16_000
            DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.play(id, data, seconds, fallbackURL: flacURL) } }
        }
    }
    private func play(_ id: UUID, _ data: Data?, _ seconds: Double, fallbackURL: URL?) {
        guard playing == id else { return }
        var p: AVAudioPlayer?
        var why = "missing file"
        if let data {
            do { p = try AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue) }
            catch { why = "wav init: \(error.localizedDescription)" }
        }
        if p == nil, let fallbackURL {
            do { p = try AVAudioPlayer(contentsOf: fallbackURL) }
            catch { why = "flac init: \(error.localizedDescription)" }
        }
        guard let p else {
            playing = nil
            Log.write("recordings: could not play one (\(why))")
            if fallbackURL == nil, let i = history.firstIndex(where: { $0.id == id }) { history[i].voice = nil; History.save(history) }
            fixed[id] = fallbackURL == nil ? L("This recording is no longer there.") : L("This recording could not be played.")
            return
        }
        p.volume = 1.0
        p.prepareToPlay()
        guard p.play() else {
            playing = nil
            Log.write("recordings: could not play one (AVAudioPlayer.play returned false)")
            fixed[id] = L("This recording could not be played.")
            return
        }
        player = p
        let duration = max(p.duration, seconds)
        let end = DispatchWorkItem { [weak self] in if self?.playing == id { self?.stopPlaying() } }
        playerEnd = end
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.2, execute: end)
    }
    func stopPlaying() {
        playerEnd?.cancel(); playerEnd = nil
        player?.stop(); player = nil
        if playing != nil { playing = nil }
    }
    func revealRecording(_ id: UUID) {
        voices.queue.async { [voices] in
            let target = voices.fileURL(for: id)
            let folder = voices.folder
            DispatchQueue.main.async {
                if let target { NSWorkspace.shared.activateFileViewerSelecting([target]) }
                else { NSWorkspace.shared.open(folder) }
            }
        }
    }

    // MARK: Deleting

    func delete(_ id: UUID) {
        if playing == id { stopPlaying() }
        drafts[id] = nil; fixed[id] = nil; saidAbout[id] = nil; handled[id] = nil
        if leftOut?.id == id { leftOut = nil }
        history.removeAll { $0.id == id }
        History.save(history)
        voices.delete([id]); countVoices()
        onChange?()
    }
    /// The sounds go, the texts in the history stay.
    func deleteRecordings() {
        stopPlaying(); leftOut = nil
        for i in history.indices { history[i].voice = nil }
        History.save(history)
        voices.deleteAll(); countVoices()
        Log.write("recordings: all deleted")
        onChange?()
    }
    func clearHistory(recordings: Bool) {
        if recordings { drafts = [:] } else { commitDrafts() }
        stopPlaying(); fixed = [:]; leftOut = nil
        history = []; History.save([])
        if recordings { voices.deleteAll(); countVoices(); DispatchQueue.global(qos: .utility).async { for o in Self.sounds.all() { Self.sounds.delete(o) } } }
        onChange?()
    }
}
