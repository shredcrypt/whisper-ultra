import AppKit
import WhisperUltraKit
import SwiftUI

@MainActor @Observable final class OverlayModel {
    enum Phase: Equatable { case hidden, starting, listening, finishing, message(String) }
    var phase = Phase.hidden
    var words: [LiveTranscript.Word] = []
    var settled = 0                 // words that did not change since the pass before
    var levels = [Float](repeating: 0, count: OverlayModel.bars)
    var locked = false
    var preview = true
    var keyName = ShortcutKey.rightOption.short
    var top = false
    var note: String?               // why it takes longer than usual
    static let bars = 28

    func show(_ heard: [LiveTranscript.Word]) {
        let next = heard.flatMap(Self.pieces)
        var same = 0
        while same < min(words.count, next.count), words[same].text == next[same].text { same += 1 }
        settled = same; words = next
    }
    /// Japanese and Chinese come as one long word. It is cut into single characters, so that the lines can break.
    private static func pieces(_ w: LiveTranscript.Word) -> [LiveTranscript.Word] {
        guard w.text.count > 1, LiveTranscript.isSpaceless(w.text) else { return [w] }
        return w.text.map { LiveTranscript.Word(text: String($0), start: w.start, end: w.end, confidence: w.confidence) }
    }
    /// No space between two of those.
    static func touch(_ a: LiveTranscript.Word, _ b: LiveTranscript.Word) -> Bool {
        a.text.count == 1 && b.text.count == 1 && (LiveTranscript.isSpaceless(a.text) || LiveTranscript.isSpaceless(b.text)) && a.start == b.start
    }
    func push(_ level: Float) { levels.removeFirst(); levels.append(level) }
    func reset() { words = []; settled = 0; locked = false; note = nil; levels = levels.map { _ in 0 } }
}

/// The small dark capsule with the moving bars, and above it the words as they are heard.
struct OverlayView: View {
    let model: OverlayModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    static let size = CGSize(width: 600, height: 230)

    private var surface: Color { scheme == .dark ? Color(white: 0.115) : Color(white: 0.985) }
    private var line: Color { Color.primary.opacity(0.10) }

    var body: some View {
        VStack(spacing: 8) {
            if model.top { pill }
            if case .message(let text) = model.phase {
                card { Text(text).font(.system(size: 13.5)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 400, alignment: .leading) }
            } else if model.preview, !model.words.isEmpty, model.phase != .hidden {
                card { LiveWords(words: model.words, settled: model.settled, done: model.phase == .finishing) }
            }
            if model.phase == .finishing, let note = model.note {
                card { Text(note).font(.system(size: 13.5)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 400, alignment: .leading) }
            }
            if !model.top { pill }
        }
        .padding(14)
        .frame(width: Self.size.width, height: Self.size.height, alignment: model.top ? .top : .bottom)
        .animation(still ? nil : .easeOut(duration: 0.14), value: model.words.isEmpty)
    }

    @ViewBuilder private var pill: some View {
        switch model.phase {
        case .hidden, .message: EmptyView()
        default:
            HStack(spacing: 10) {
                Bars(levels: model.levels, quiet: model.phase != .listening || still)
                    .frame(width: CGFloat(OverlayModel.bars) * 4, height: 22)
                if model.locked {
                    Text(L("Tap {1} to finish", model.keyName)).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 16, style: .circular).fill(surface).shadow(color: .black.opacity(0.22), radius: 4, y: 2))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .circular).strokeBorder(line, lineWidth: 1))
        }
    }
    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content().padding(.horizontal, 16).padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(surface).shadow(color: .black.opacity(0.22), radius: 4, y: 2))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(line, lineWidth: 1))
    }
}

/// The newest three lines. Settled words are solid, the ones still being worked out are lighter, and a word the
/// computer is unsure about is underlined, so a mistake can be seen while there is still time to say it again.
struct LiveWords: View {
    let words: [LiveTranscript.Word]
    let settled: Int
    let done: Bool
    private static let font = NSFont.systemFont(ofSize: 16)
    private static let width: CGFloat = 500
    private static let lineGap: CGFloat = 4

    /// The last ones worked out: in a long dictation only the end changes.
    @MainActor private static var last: (words: [LiveTranscript.Word], lines: [Range<Int>]) = ([], [])
    @MainActor static func newLines(_ words: [LiveTranscript.Word]) -> [Range<Int>] {
        var same = 0; let most = min(words.count, last.words.count)
        while same < most, words[same].text == last.words[same].text { same += 1 }
        // A line stays when the word that no longer fitted into it is still the same.
        let whole = Array(last.lines.prefix { $0.upperBound < same })
        last = (words, whole + lines(words, from: whole.last?.upperBound ?? 0))
        return last.lines
    }
    /// Breaks the words into lines by hand: a finished line never jumps, and only the last three are drawn.
    static func lines(_ words: [LiveTranscript.Word], from start: Int = 0) -> [Range<Int>] {
        var out: [Range<Int>] = [], from = start, w: CGFloat = 0
        let space = (" " as NSString).size(withAttributes: [.font: font]).width
        for i in start..<max(start, words.count) {
            let word = words[i]
            let ww = (word.text as NSString).size(withAttributes: [.font: font]).width
            let gap = i > from && !OverlayModel.touch(words[i - 1], word) ? space : 0
            if i > from, w + gap + ww > width { out.append(from..<i); from = i; w = ww } else { w += gap + ww }
        }
        if from < words.count { out.append(from..<words.count) }
        return out
    }
    var body: some View {
        let all = Self.newLines(words), shown = all.suffix(3)
        VStack(alignment: .leading, spacing: Self.lineGap) {
            ForEach(Array(shown), id: \.lowerBound) { r in
                Text(styled(r)).font(Font(Self.font)).lineLimit(1).fixedSize()
            }
        }
        .frame(minWidth: 60, maxWidth: Self.width, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
    }
    private func styled(_ r: Range<Int>) -> AttributedString {
        var s = AttributedString()
        for i in r {
            var w = AttributedString(words[i].text)
            w.foregroundColor = done || i < settled ? .primary : .secondary
            if words[i].confidence < 0.6 { w.underlineStyle = Text.LineStyle(pattern: .dot, color: .orange) }
            s += w
            if i < r.upperBound - 1, !OverlayModel.touch(words[i], words[i + 1]) { s += AttributedString(" ") }
        }
        return s
    }
}

struct Bars: View {
    let levels: [Float]
    let quiet: Bool
    var body: some View {
        Canvas { g, size in
            let n = levels.count
            for i in 0..<n {
                let centre = 1 - abs((Double(i) + 0.5) / Double(n) * 2 - 1)
                let v = quiet ? 0 : Double(levels[i])
                let h = 2 + (size.height - 3) * v * (0.33 + 0.67 * centre.squareRoot())
                let r = CGRect(x: Double(i) * 4 + 1, y: (size.height - h) / 2, width: 2, height: h)
                g.fill(Path(roundedRect: r, cornerRadius: 1), with: .color(.primary.opacity(0.28 + 0.72 * v)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A window that never takes focus, never catches a click, and shows on every desktop.
@MainActor final class OverlayWindow {
    let model = OverlayModel()
    private let panel: NSPanel
    private var hide: DispatchWorkItem?
    private var clickWatch: [Any] = []
    /// The checks look at `model` instead: nothing of theirs may show up on the screen of somebody who is working.
    static var onScreen = true

    init() {
        panel = NSPanel(contentRect: CGRect(origin: .zero, size: OverlayView.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.level = .statusBar; panel.ignoresMouseEvents = true; panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false; panel.animationBehavior = .none
        panel.contentView = NSHostingView(rootView: OverlayView(model: model))
    }
    func show(_ phase: OverlayModel.Phase) {
        hide?.cancel(); hide = nil
        stopClickWatch()
        model.phase = phase
        if Self.onScreen, !panel.isVisible { place(); panel.orderFrontRegardless() }
    }
    private func place() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.main ?? NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.screens.first
        guard let f = screen?.visibleFrame else { return }
        let y = model.top ? f.maxY - OverlayView.size.height - 4 : f.minY + 18
        panel.setFrame(CGRect(x: f.midX - OverlayView.size.width / 2, y: y, width: OverlayView.size.width, height: OverlayView.size.height), display: false)
    }
    /// One message at a time, brief enough to stay out of the way, and dismissed immediately on any click.
    func message(_ text: String) {
        model.reset(); show(.message(text))
        let w = DispatchWorkItem { [weak self] in self?.close() }
        hide = w
        let seconds = min(3.0, max(1.5, Double(text.count) * (LiveTranscript.isSpaceless(text) ? 0.05 : 0.02)))
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
        if Self.onScreen { startClickWatch() }
    }
    private func startClickWatch() {
        stopClickWatch()
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.close() } }
        }) { clickWatch.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.close() } }
            return event
        }) { clickWatch.append(l) }
    }
    private func stopClickWatch() {
        for m in clickWatch { NSEvent.removeMonitor(m) }
        clickWatch.removeAll()
    }
    func close() { hide?.cancel(); hide = nil; stopClickWatch(); model.phase = .hidden; model.reset(); panel.orderOut(nil) }
}
