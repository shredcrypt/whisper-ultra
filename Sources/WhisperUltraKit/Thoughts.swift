import Foundation

/// A second thought that begins with "I", "you" or "it" and says something else: "I will take the train. Actually, I love the train.",
/// "I will send you the photos. Actually, you took the photos." A correction says the same thing with one difference: "I'll email Tom,
/// actually, I'll call Tom.", "I went by bus, sorry, I went by train." Two differences or more are two thoughts, and both stay. English only.
struct Thought {
    enum Frame { case plan, now, past }
    /// The words before the apostrophe, the verb in its plain form, when it is, and whether it tells how things are, not what is done.
    var who: String, verb: String, frame: Frame, state: Bool, at: Int

    private static func set(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
    static let persons = set("i you he she we they it")
    private static let modals = set("will would can could shall should may might must won't wouldn't can't couldn't shouldn't mustn't cannot gonna")
    private static let doing = set("do does don't doesn't"), did = set("did didn't")
    private static let being = set("am is are isn't aren't"), was = set("was were wasn't weren't")
    private static let having = set("have has haven't hasn't"), had = set("had hadn't")
    private static let small = set("not never always already just really only also still even actually probably definitely certainly maybe usually often sometimes rarely simply honestly totally absolutely both all once almost kind sort of rather quite so ever now then finally")
    private static let states = set("be have love hate like miss need want know own prefer enjoy adore remember think believe hope mean live belong fit hurt cost look seem feel sound taste smell understand trust deserve regret dislike fear owe contain matter doubt suppose wish recognise recognize")
    private static let plain: [String: String] = {
        let all = "take took taken send sent buy bought eat ate eaten write wrote written get got gotten make made meet met find found give gave given speak spoke spoken forget forgot forgotten sell sold choose chose chosen hide hid hidden bite bit bitten swim swam sing sang sink sank shake shook shoot shot swear swore tear tore torn wear wore worn hear heard dig dug forgive forgave hang hung lend lent light lit feed fed flee fled lay laid lie lied ride rode ridden seek sought shine shone shrink shrank stick stuck sting stung strike struck sweep swept swing swung understand understood see saw seen do did done drink drank drunk go went gone come came say said tell told lose lost break broke broken feel felt fall fell fallen think thought know knew known leave left keep kept hold held stand stood sit sat pay paid spend spent build built bring brought catch caught teach taught run ran ring rang begin began begun become became grow grew grown throw threw thrown draw drew drawn fly flew flown drive drove driven rise rose freeze froze frozen steal stole stolen win won sleep slept wake woke woken deal dealt slide slid have had be been mean meant"
        let bases = set("take send buy eat write get make meet find give speak forget sell choose hide bite swim sing sink shake shoot swear tear wear hear dig forgive hang lend light feed flee lay lie ride seek shine shrink stick sting strike sweep swing understand see do drink go come say tell lose break feel fall think know leave keep hold stand sit pay spend build bring catch teach run ring begin become grow throw draw fly drive rise freeze steal win sleep wake deal slide have be mean")
        var out: [String: String] = [:], base = ""
        for w in all.split(separator: " ").map(String.init) { if bases.contains(w) { base = w } else { out[w] = base } }
        return out
    }()
    private static let same = set("put cut set let hit shut hurt cost read beat spread")
    /// "ripped" is "rip", "loves" is "love", "selling" is "sell": near enough to know the same verb again.
    static func base(_ w: String) -> String {
        if let p = plain[w] { return p }
        var x = w
        if x.count > 4, x.hasSuffix("ing") { x.removeLast(3) } else if x.count > 3, x.hasSuffix("ied") || x.hasSuffix("ies") { x = x.dropLast(3) + "y" } else if x.count > 3, x.hasSuffix("ed") { x.removeLast(2) } else if x.count > 2, x.hasSuffix("s"), !x.hasSuffix("ss") { x.removeLast(); if x.hasSuffix("e"), states.contains(String(x.dropLast())) { x.removeLast() } }
        if x == w { return w }
        for y in [x, x + "e", String(x.dropLast())] where states.contains(y) || plain.values.contains(y) { return y }
        if x.count > 3, x.last == x.dropLast().last, !"sl".contains(x.last!) { x.removeLast() }
        if x.count > 2, x.hasSuffix("e") { x.removeLast() }
        return x
    }
    private static func isPast(_ w: String) -> Bool { plain[w] != nil && !w.hasSuffix("ing") || w.count > 3 && w.hasSuffix("ed") && !["need", "feed", "speed", "bleed", "proceed", "succeed", "exceed"].contains(w) }

    /// What is said from `k` on, when a person or "it" says or does it there: "you took …", "we're selling …", "I don't need …".
    static func read(_ b: [String], _ k: Int, _ end: Int) -> Thought? {
        guard k < end, k < b.count else { return nil }
        let who = String(b[k].prefix { $0 != "'" })
        guard persons.contains(who) else { return nil }
        var v = k + 1, frame = Frame.now, plan = false
        func skip() { while v < end, small.contains(b[v]) || b[v].hasSuffix("ly") && b[v].count > 4 && !["reply", "supply", "apply", "rely", "imply"].contains(b[v]) { v += 1 } }
        /// After "am", "is", "are", "was", "were".
        func be(_ past: Bool) -> Thought? {
            skip()
            guard v < end else { return nil }
            if b[v] == "gonna" || b[v] == "going" && v + 2 < end && b[v + 1] == "to" && !Polish.isFunctionWord(b[v + 2]) { v += b[v] == "gonna" ? 1 : 2; return v < end ? Thought(who: who, verb: base(b[v]), frame: past ? .past : .plan, state: false, at: v) : nil }
            if b[v].count > 4, b[v].hasSuffix("ing"), !["morning", "evening", "boring", "interesting", "amazing", "nothing", "something", "anything", "everything", "exciting", "annoying"].contains(b[v]) { return Thought(who: who, verb: base(b[v]), frame: past ? .past : .plan, state: false, at: v) }
            return Thought(who: who, verb: "be", frame: past ? .past : .now, state: true, at: v)
        }
        switch b[k].drop(while: { $0 != "'" }) {
        case "'m", "'re": return be(false)
        case "'s": if v < end, isPast(b[v]), !["tired", "bored", "closed", "supposed", "called"].contains(b[v]) { return Thought(who: who, verb: base(b[v]), frame: .past, state: false, at: v) }; return be(false)
        case "'ll", "'d": plan = true
        case "'ve": frame = .past
        case "": break
        default: return nil
        }
        var asked = false
        while v < end {
            skip()
            guard v < end else { return nil }
            let w = b[v]
            if modals.contains(w) { plan = true; asked = true; v += 1; continue }
            if doing.contains(w), v + 1 < end, !Polish.isFunctionWord(b[v + 1]) || small.contains(b[v + 1]) { asked = true; v += 1; continue }
            if did.contains(w), w == "didn't" || v + 1 < end && !Polish.isFunctionWord(b[v + 1]) { asked = true; frame = .past; v += 1; continue }
            if being.contains(w) || was.contains(w) { v += 1; return be(was.contains(w)) }
            if having.contains(w) || had.contains(w) {
                var n = v + 1; while n < end, small.contains(b[n]) { n += 1 }
                if n < end, b[n] == "been" { v = n + 1; return be(true) }
                if n < end, !plan || w == "have", isPast(b[n]) || same.contains(b[n]) { return Thought(who: who, verb: base(b[n]), frame: .past, state: false, at: n) }
                if n < end, b[n] == "to", n + 1 < end { v = n + 1; plan = plan || having.contains(w); if had.contains(w) { frame = .past }; continue }
                return Thought(who: who, verb: "have", frame: plan ? .plan : had.contains(w) || frame == .past ? .past : .now, state: !plan, at: v)
            }
            // "I want to take", "I need to go", "we'd like to stay"
            if ["want", "wants", "need", "needs", "like", "love", "plan", "hope", "try", "wanna"].contains(w), v + 2 < end || w == "wanna", w == "wanna" || b[v + 1] == "to", v + 1 < end { plan = true; v += w == "wanna" ? 1 : 2; continue }
            guard !Polish.isPlan(w), !["to", "and", "or", "but", "the", "a", "an", "in", "on", "at", "who", "that", "which", "me", "him", "them", "us"].contains(w), !persons.contains(w) else { return nil }
            let verb = base(w), past = !asked && isPast(w)
            return Thought(who: who, verb: verb, frame: plan ? .plan : past || frame == .past ? .past : .now, state: !plan && states.contains(verb), at: v)
        }
        return nil
    }
    /// The same for what was said first, from `s` to its end at `end`: also "Can you send …?", "Send me …", "Let's take …".
    static func first(_ b: [String], _ s: Int, _ end: Int) -> Thought? {
        var a = s; while a < end, ["please", "just", "also", "then", "hey", "okay", "ok", "and", "so", "but", "well", "oh", "um", "uh", "yeah", "yes", "maybe", "today", "tomorrow", "tonight", "later"].contains(b[a]) { a += 1 }
        guard a < end else { return nil }
        if let t = read(b, a, end) {
            // "I want the salad" is a plan too, like "I'll have the salad".
            if t.frame == .now, ["want", "need"].contains(t.verb) { return Thought(who: t.who, verb: t.verb, frame: .plan, state: false, at: t.at) }
            return t
        }
        if modals.contains(b[a]), a + 2 < end, persons.contains(b[a + 1]) {
            var v = a + 2; while v < end, small.contains(b[v]) || b[v] == "please" { v += 1 }
            return v < end ? Thought(who: b[a + 1], verb: base(b[v]), frame: .plan, state: false, at: v) : nil
        }
        if doing.contains(b[a]) || did.contains(b[a]), a + 2 < end, persons.contains(b[a + 1]) {
            let verb = base(b[a + 2]); return Thought(who: b[a + 1], verb: verb, frame: did.contains(b[a]) ? .past : .now, state: states.contains(verb), at: a + 2)
        }
        if b[a] == "let's", a + 1 < end { return Thought(who: "we", verb: base(b[a + 1]), frame: .plan, state: false, at: a + 1) }
        if Kinds.isDoing(b[a]), !b[(a + 1)..<min(end, a + 6)].contains(where: { being.contains($0) || was.contains($0) || modals.contains($0) || having.contains($0) || had.contains($0) || $0.hasSuffix("'s") && persons.contains(String($0.dropLast(2))) }), !Polish.isPlan(b[a]), !Polish.isFunctionWord(b[a]) { return Thought(who: "you", verb: base(b[a]), frame: .plan, state: false, at: a) }
        return nil
    }
    /// The two are two thoughts, not one put right.
    func differs(from old: Thought) -> Bool {
        let verb = verb != old.verb, who = who != old.who, frame = frame != old.frame
        return verb && (who || frame || state != old.state) || who && frame
    }
}
