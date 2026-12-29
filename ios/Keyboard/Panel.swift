import UIKit

/// What the keyboard shows. All of it is one big button, and it counts from the moment a finger lands on it.
final class Panel: UIView {
    enum Look: Equatable {
        case opening                    // the microphone is about to come on
        case listening
        case writing(String)            // working out the text; the reason when it takes longer
        case resting(String, String)    // not listening: a title, and what a tap does
    }
    var look = Look.opening { didSet { if look != oldValue { show() } } }
    /// The words so far.
    var words = "" { didSet { if words != oldValue { show() } } }
    /// A line under the words while listening.
    var note: String? { didSet { if note != oldValue { show() } } }
    var level: Float = 0 { didSet { wave.push(CGFloat(level)) } }
    /// The finger came down so many milliseconds ago.
    var onTap: ((Double) -> Void)?
    var onBack: (() -> Void)?, onLast: (() -> Void)?
    /// Shows the key that types what was said last time.
    var offersLast = false { didSet { last.isHidden = !offersLast } }

    private let key = UIView(), text = UILabel(), hint = UILabel(), wave = Wave(), back = UIButton(type: .system), last = UIButton(type: .system), spinner = UIActivityIndicatorView(style: .medium)

    override init(frame: CGRect) {
        super.init(frame: frame)
        // iOS gives a keyboard no touches where nothing is drawn. So the edges are never quite clear, and the rest is a key that can be seen.
        backgroundColor = UIColor(white: 0.5, alpha: 0.03)
        isMultipleTouchEnabled = true
        key.backgroundColor = Self.up; key.layer.cornerRadius = 22; key.layer.cornerCurve = .continuous
        key.isUserInteractionEnabled = false
        text.numberOfLines = 4
        text.lineBreakMode = .byTruncatingHead
        text.textAlignment = .center
        text.adjustsFontForContentSizeCategory = true
        text.maximumContentSizeCategory = .accessibilityMedium
        hint.font = .preferredFont(forTextStyle: .subheadline)
        hint.adjustsFontForContentSizeCategory = true
        hint.maximumContentSizeCategory = .accessibilityMedium
        hint.textAlignment = .center
        hint.numberOfLines = 2
        hint.textColor = .secondaryLabel
        var c = UIButton.Configuration.plain()
        c.image = UIImage(systemName: "keyboard", withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .regular))
        c.baseForegroundColor = .label
        back.configuration = c
        back.accessibilityLabel = "Back to the keyboard without typing. What you said is kept"
        back.addAction(UIAction { [weak self] _ in self?.onBack?() }, for: .touchDown)
        c = .gray()
        c.title = "Type my last words"; c.cornerStyle = .capsule; c.buttonSize = .small; c.baseForegroundColor = .label
        last.configuration = c
        last.isHidden = true
        last.addAction(UIAction { [weak self] _ in self?.onLast?() }, for: .touchDown)
        spinner.hidesWhenStopped = true
        for v in [key, text, hint, wave, spinner, back, last] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        for v in [text, hint, wave, spinner] as [UIView] { v.isUserInteractionEnabled = false }
        hint.setContentCompressionResistancePriority(.required, for: .vertical)
        NSLayoutConstraint.activate([
            key.topAnchor.constraint(equalTo: back.bottomAnchor, constant: 2), key.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            key.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6), key.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            back.topAnchor.constraint(equalTo: topAnchor, constant: 2), back.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            back.widthAnchor.constraint(equalToConstant: 48), back.heightAnchor.constraint(equalToConstant: 44),
            last.centerYAnchor.constraint(equalTo: back.centerYAnchor), last.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            text.topAnchor.constraint(greaterThanOrEqualTo: key.topAnchor, constant: 8),
            text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24), text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
            text.centerYAnchor.constraint(equalTo: key.centerYAnchor, constant: -24).with(.defaultLow),
            wave.topAnchor.constraint(greaterThanOrEqualTo: text.bottomAnchor, constant: 8),
            wave.centerXAnchor.constraint(equalTo: centerXAnchor), wave.widthAnchor.constraint(equalToConstant: 160), wave.heightAnchor.constraint(equalToConstant: 36),
            wave.bottomAnchor.constraint(equalTo: hint.topAnchor, constant: -8),
            spinner.centerXAnchor.constraint(equalTo: wave.centerXAnchor), spinner.centerYAnchor.constraint(equalTo: wave.centerYAnchor),
            hint.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24), hint.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
            hint.bottomAnchor.constraint(equalTo: key.bottomAnchor, constant: -10)
        ])
        isAccessibilityElement = false
        show()
    }
    required init?(coder: NSCoder) { fatalError() }

    private static let up = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.14) : UIColor(white: 1, alpha: 0.75) }
    private static let down = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.30) : UIColor(white: 0, alpha: 0.14) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        key.backgroundColor = Self.down
        onTap?((ProcessInfo.processInfo.systemUptime - (touches.first?.timestamp ?? ProcessInfo.processInfo.systemUptime)) * 1000)
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { lift() }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { lift() }
    private func lift() { UIView.animate(withDuration: 0.15, delay: 0, options: .allowUserInteraction) { self.key.backgroundColor = Self.up } }

    /// iOS holds touches back near the edges of the screen, in case they become a swipe of its own. A key cannot wait for that.
    func takeTouchesAtOnce() {
        for g in window?.gestureRecognizers ?? [] { g.delaysTouchesBegan = false }
    }

    private func show() {
        var small = false
        switch look {
        case .opening:
            text.text = "Starting…"; hint.text = " "; wave.isHidden = true; spinner.stopAnimating()
            text.textColor = .secondaryLabel
        case .listening:
            text.text = words.isEmpty ? "Speak now" : words; small = !words.isEmpty
            text.textColor = .label
            hint.text = [note, "Tap when you're done"].compactMap { $0 }.joined(separator: "\n")
            wave.isHidden = false; spinner.stopAnimating()
        case .writing(let why):
            text.text = words.isEmpty ? "Writing…" : words; small = !words.isEmpty
            text.textColor = .secondaryLabel
            hint.text = why.isEmpty ? " " : why
            wave.isHidden = true; spinner.startAnimating()
        case .resting(let title, let tap):
            text.text = title; small = title.count > 40
            text.textColor = .label
            hint.text = tap; wave.isHidden = true; spinner.stopAnimating()
        }
        text.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: small ? .systemFont(ofSize: 18) : .systemFont(ofSize: 24, weight: .semibold))
        accessibilityLabel = [text.text, hint.text].compactMap { $0 }.joined(separator: ". ")
    }
}

extension NSLayoutConstraint {
    func with(_ p: UILayoutPriority) -> NSLayoutConstraint { priority = p; return self }
}

/// Bars that follow the voice, so that it is plain to see that the microphone hears something.
final class Wave: UIView {
    private var bars = [CALayer](), levels: [CGFloat] = Array(repeating: 0, count: 21)
    override init(frame: CGRect) {
        super.init(frame: frame)
        bars = levels.map { _ in let l = CALayer(); l.cornerCurve = .continuous; layer.addSublayer(l); return l }
        isAccessibilityElement = false
    }
    required init?(coder: NSCoder) { fatalError() }
    func push(_ v: CGFloat) { levels.removeFirst(); levels.append(max(0, min(1, v))); setNeedsLayout() }
    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let w = 4.0, gap = (bounds.width - w * Double(bars.count)) / Double(bars.count - 1)
        for (i, b) in bars.enumerated() {
            let h = max(w, levels[i] * bounds.height)
            b.frame = CGRect(x: Double(i) * (w + gap), y: (bounds.height - h) / 2, width: w, height: h)
            b.cornerRadius = w / 2
            b.backgroundColor = UIColor.systemRed.resolvedColor(with: traitCollection).cgColor
        }
        CATransaction.commit()
    }
}
