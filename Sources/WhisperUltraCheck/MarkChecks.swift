import Foundation
import WhisperUltraKit

/// Without full stops and commas, for chats: only those go, and never one that a number, a word or an address needs.
func markChecks() -> Int {
    var bad = 0
    func expect(_ got: String, _ want: String, _ what: String) { if got != want { bad += 1; print("WRONG  \(what)\n  got:  \(got.debugDescription)\n  want: \(want.debugDescription)") } }
    let cases: [(String, String)] = [       // empty = must stay as it is
        ("Running late, sorry. See you at 6:30.", "Running late sorry See you at 6:30"),
        ("Are you coming, or not?", "Are you coming or not?"), ("Yes! No, wait.", "Yes! No wait"),
        ("Well, yes, of course, thanks, bye.", "Well yes of course thanks bye"), ("Okay.", "Okay"), ("no , thanks .", "no thanks "),
        // Part of a number, a word or an address
        ("It costs 3.50, not 1,000.", "It costs 3.50 not 1,000"), ("Version 2.1.3 is out.", "Version 2.1.3 is out"),
        ("It's on example.com, or mail jane.doe@example.com.", "It's on example.com or mail jane.doe@example.com"),
        ("In 2026, 30 people came.", "In 2026, 30 people came"), ("I have 5. 6 is too many.", "I have 5. 6 is too many"),
        ("It was $20, $5 more than before.", "It was $20, $5 more than before"), ("Bring 5, please.", "Bring 5 please"),
        ("She moved to the U.S. last year, e.g. to Boston.", "She moved to the U.S. last year e.g. to Boston"),
        ("See you at 6 p.m. or 9 a.m.", "See you at 6 pm or 9 am"), ("Dr. Lee, please.", "Dr Lee please"),
        ("Wait... what?", ""), ("Hm… okay", ""), ("What time?", ""), ("Note: bring the keys; and a coat!", ""),
        // Quotes and brackets
        ("She said “okay.” Then she left (at noon).", "She said “okay” Then she left (at noon)"), ("“Fine,” he said.", "“Fine” he said"),
        // Lists and lines
        ("To do:\n1. Call Bob, please\n2. Sleep\n\nThanks.", "To do:\n1. Call Bob please\n2. Sleep\n\nThanks"), ("- Milk\n- Eggs, two\n- Bread", "- Milk\n- Eggs two\n- Bread"),
        ("First line.\nSecond line.", "First line\nSecond line"),
        // Other languages
        ("我晚一點到，抱歉。六點半見。", "我晚一點到 抱歉 六點半見"), ("你好嗎？我很好。", "你好嗎？我很好"), ("買牛奶、雞蛋、麵包。", "買牛奶 雞蛋 麵包"), ("他說「好。」", "他說「好」"),
        ("Es kostet 3,50 Euro, oder?", "Es kostet 3,50 Euro oder?"),
        ("", ""), (".", ""), (" ", ""), (", ,", ""),
    ]
    for (said, want) in cases {
        let got = Marks.leaveOut(said)
        expect(got, want.isEmpty ? said : want, "marks: \(said.debugDescription)")
        expect(Marks.leaveOut(got), got, "marks, twice: \(said.debugDescription)")
    }
    // Whatever comes: no letter and no number is lost.
    var dice = SystemRandomNumberGenerator()
    let parts = Array("..,,  。，、ab1 2$€\n\"”)pmPM-?… U我")
    for _ in 0..<20_000 {
        let t = String((0..<Int.random(in: 0...14, using: &dice)).map { _ in parts.randomElement(using: &dice)! })
        func core(_ x: String) -> String { x.filter { $0.isLetter || $0.isNumber || "?-$€".contains($0) } }
        let got = Marks.leaveOut(t, but: Bool.random(using: &dice) ? ["a, b.", "1."] : [])
        if core(got) != core(t) { bad += 1; print("WRONG  marks lost more: \(t.debugDescription) → \(got.debugDescription)"); break }
    }
    // A voice snippet is typed the way it was written.
    expect(Marks.leaveOut("Hi, send it to 5 Main St., Apt. 2, thanks.", but: ["5 Main St., Apt. 2"]), "Hi send it to 5 Main St., Apt. 2 thanks", "marks: a snippet stays")
    var s = Settings()
    let text = "Yes, sure."
    expect(s.written(text, in: "org.whispersystems.signal-desktop"), text, "marks: everywhere at first")
    s.marks = .notInChats
    expect(s.written(text, in: "org.whispersystems.signal-desktop"), "Yes sure", "marks: not in Signal")
    expect(s.written(text, in: "com.apple.mail"), text, "marks: but in Mail"); expect(s.written(text, in: nil), text, "marks: and where nobody knows")
    s.marks = .nowhere
    expect(s.written(text, in: "com.apple.mail"), "Yes sure", "marks: nowhere"); expect(s.written(text, in: nil), "Yes sure", "marks: nowhere at all")
    let back = (try? JSONEncoder().encode(s)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
    expect(back?.marks.rawValue ?? "-", "nowhere", "marks: saved")
    return bad
}
