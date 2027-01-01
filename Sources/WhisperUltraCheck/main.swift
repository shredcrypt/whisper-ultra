// Checks for everything that doesn't need a person. Without recordings: rules | learn | hints | voice.
// With your own (a manifest is a JSON list of { cond, path, ref, dur }): live <manifest> <n> | long <manifest> | own <scenes> <list> <out> | own-live <scenes> <list>
import AVFoundation
import FluidAudio
import Foundation
import WhisperUltraKit
import SQLite3
import Synchronization

struct Item: Codable { let cond: String; let path: String; let ref: String; let dur: Double }
setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
if let l = ProcessInfo.processInfo.environment["LEAD"].flatMap(Int.init) { FastTdt.leadSteps = l }
if let f = ProcessInfo.processInfo.environment["ISOLATOR"] { Isolator.folder = URL(fileURLWithPath: f, isDirectory: true) }
func load(_ path: String) -> [Float] {
    let f = try! AVAudioFile(forReading: URL(fileURLWithPath: path), commonFormat: .pcmFormatFloat32, interleaved: false)
    precondition(f.processingFormat.sampleRate == 16_000)
    let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!
    try! f.read(into: b)
    return Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
}
func words(_ s: String) -> [LiveTranscript.Word] {
    s.split(separator: " ").enumerated().map { (i, w) -> LiveTranscript.Word in
        let at = Double(i) * 0.4
        return LiveTranscript.Word(text: String(w), start: at, end: at + 0.3, confidence: 0.9)
    }
}

/// Which part of the long lists of sentences this run takes, so that several runs can go side by side.
let share: (part: Int, of: Int) = {
    if args.count > 2, args[2] == "rest" { return (0, 0) }
    let n = (args.count > 2 ? args[2] : "").split(separator: "/").compactMap { Int($0) }
    return n.count == 2 && n[0] >= 1 && n[0] <= n[1] ? (n[0] - 1, n[1]) : (0, 1)
}()
extension Array { var share: [Element] { let s = WhisperUltraCheck.share; return s.of == 1 ? self : s.of == 0 ? [] : enumerated().filter { $0.offset % s.of == s.part }.map(\.element) } }

/// Plays sound at the speed of a real microphone, in 10 ms blocks.
final class Player: SoundSource {
    var onSound: ((UnsafeBufferPointer<Float>, Double) -> Void)?
    var sound: [Float] = [], startDelay = 0.0
    /// Nothing comes between these two moments (ms), then all of it at once: a Mac that is busy with something else.
    var stall: Range<Double>?
    private var running = false
    private let at = Mutex(0)
    /// Speaks from the start again, without the microphone stopping.
    func rewind() { at.withLock { $0 = 0 } }
    func start(_ wanted: [String], done: @escaping (Result<Double, Error>) -> Void) {
        if running { done(.success(0)); return }        // like the real one: it just stays on
        running = true; rewind()
        let x = sound, t0 = nowMs() + startDelay
        done(.success(startDelay))
        let t = Thread { [self] in
            var n = 0
            while running {
                n += 1
                let i = at.withLock { i in defer { i += 160 }; return i }
                let due = t0 + Double(n) * 10
                let wait = (stall.map { $0.contains(due - t0) ? t0 + $0.upperBound : due } ?? due) - nowMs(); if wait > 0 { usleep(UInt32(wait * 1000)) }
                let block = i + 160 <= x.count ? Array(x[i..<(i + 160)]) : (0..<160).map { _ in Float.random(in: -2e-5...2e-5) }
                block.withUnsafeBufferPointer { onSound?($0, due) }
            }
        }
        t.qualityOfService = .userInteractive; t.start()
    }
    func stop() { running = false }
}

switch args[1] {
case "rules":
    var s = Settings()
    s.dictionary = ["Claude", "Claude code", "T3 code", "webvue.com", "Catsly", "Pamance", "pamance.xyz", "gemini", "sam.lee@example.com", "wispr flow", "Auto-settle"].map { DictionaryEntry(term: $0) }
        + [DictionaryEntry(term: "Handy", aliases: ["andy app"]), DictionaryEntry(term: "Webvue", aliases: ["web view"]), DictionaryEntry(term: "Supabase")]
    s.correctionCue = "scratch that"
    let p = Polish(settings: s)
    var bad = 0
    bad += listChecks() + tidyChecks() + slipChecks()
    // "rules 2/4": the second quarter of the long lists of sentences. "rules rest": everything else.
    if share.of > 1 { print("rules \(share.part + 1) of \(share.of): \(bad == 0 ? "all right" : "\(bad) wrong")"); exit(bad == 0 ? 0 : 1) }
    bad += numberChecks() + markChecks() + appFixChecks()
    for (say, want) in [
        ("I, um, think so.", "I think so."), ("Um, hello there.", "Hello there."), ("I think so, uh.", "I think so."),
        ("Uh-huh, that works.", "Uh-huh, that works."), ("It is, uh, fine", "It is fine"), ("Hmm.", ""),
        ("I can be there at 7 30.", "I can be there at 7:30."), ("I can be there at 7.30.", "I can be there at 7:30."), ("See you at 7.30 tonight.", "See you at 7:30 tonight."), ("The rate stayed at 7.30.", "The rate stayed at 7.30."), ("It is at 7.30 percent.", "It is at 7.30 percent."), ("Before 7 05 pm, please", "Before 7:05 pm, please"), ("We had 7 30 minute calls.", "We had 7 30 minute calls."), ("Look at 7 30 minute calls.", "Look at 7 30 minute calls."), ("At 7 30 45 it rang.", "At 7 30 45 it rang."),
        ("Meet at six thirty.", "Meet at 6:30."), ("Meet at six thirty-five, okay?", "Meet at 6:35, okay?"), ("At six thirty five pm we go.", "At 6:35 pm we go."),
        ("From nine oh five to ten fifteen.", "From 9:05 to 10:15."), ("Eleven thirty am works.", "11:30 am works."), ("It is seven fifteen.", "It is seven fifteen."),
        ("It costs five fifty.", "It costs five fifty."), ("Around five fifty bucks.", "Around five fifty bucks."), ("After two twenty minute calls.", "After two twenty minute calls."),
        ("Call five five five one two.", "Call five five five one two."), ("Pick ten eleven or twelve.", "Pick ten eleven or 12."), ("I need twenty five.", "I need 25."),
        ("It is twenty twenty six.", "It is 2026."), ("Three hundred and five people.", "305 people."), ("At ten, twenty people came.", "At 10, 20 people came."),
        ("By two thousand and thirty.", "By 2030."), ("About ten percent.", "About 10%."), ("At twenty five.", "At 25."), ("At one hundred twenty.", "At 120."),
        ("Before twelve, thirty came.", "Before 12, 30 came."), ("Two million people.", "2 million people."), ("Until one ten.", "Until 1:10."), ("Around two fifty.", "Around two fifty."), ("Cut by six thirty.", "Cut by six thirty."), ("At two fifty each.", "At two fifty each."),
        ("One point five million dollars.", "1.5 million dollars."), ("Version three point two, please.", "Version 3.2, please."), ("Up twenty point five percent.", "Up 20.5%."), ("It is zero point zero five.", "It is 0.05."),
        ("At this point five people left.", "At this point five people left."), ("One point. Five left.", "One point. Five left."), ("One hundred point five.", "100.5."), ("A ten point plan.", "A 10 point plan."), ("One two three.", "One two three."),
        ("Open cloud code now.", "Open Claude code now."), ("The cloud is grey.", "The cloud is grey."),
        ("I use T three code daily.", "I use T3 code daily."), ("I use t3 code.", "I use T3 code."),
        ("Post it on web view.", "Post it on Webvue."), ("Go to webvue dot com, please.", "Go to webvue.com, please."),
        ("Web vue's rules changed.", "Webvue's rules changed."), ("The cats like it.", "The cats like it."),
        ("Her family is here.", "Her family is here."), ("Ask Gemini.", "Ask Gemini."), ("ask gemini", "ask gemini"),
        ("Mail sam dot lee at example dot com today.", "Mail sam.lee@example.com today."),
        ("Try the andy app.", "Try the Handy."), ("Host it on Superbase.", "Host it on Supabase."), ("A super base for it.", ""), ("Pamence is ready.", "Pamance is ready."),
        ("Send it Monday. Bring cake. Scratch that. bring pie.", "Send it Monday. Bring pie."),
        ("Send it Monday. Bring cake. Bring soda. Scratch that. Scratch that. bring pie.", "Send it Monday. Bring pie."),
        ("We need a claw, dear.", "We need a claw, dear."), ("Clouds and clowns.", "Clouds and clowns."),
        ("A web's view of it.", "A web's view of it."), ("Send the paman's invoice.", "Send the Pamance invoice."), ("The code is handy.", "The code is Handy."),
        // Ordinary words that sound like a name together: nothing may be joined or lost.
        ("It is a hidden gem in town.", ""), ("There is a gem in my pocket.", ""), ("My cats let me know.", ""), ("The cats all came.", ""), ("The cats lay it on thick.", ""),
        ("Do the cats lie about it?", ""), ("The gem in it.", ""), ("Cats like you.", ""), ("He called code review useless.", ""), ("The app auto settles it.", ""), ("A whisper flew by.", ""),
        ("I use whisper flow a lot.", "I use wispr flow a lot."), ("Pamans he said.", "Pamance he said."), ("Ask catsley all of it.", "Ask Catsly all of it."), ("Pam ance is ready.", "Pamance is ready."),
        // The cue is obeyed only when it stands alone.
        ("Send the report today. You should not scratch that bite.", ""), ("If it itches, scratch that itch.", ""), ("Call Bob, scratch that, call Ann.", "Call Ann."), ("You should not scratch that.", ""),
        ("The nineteen nineties were good.", "The 1990s were good."), ("In the nineteen-eighties, yes.", "In the 1980s, yes."), ("The nineteen hundreds.", "The 1900s."), ("The twenty twenties.", "The 2020s."), ("The nineties.", ""), ("Ten thousands of them.", ""),
        ("The one hundred and first day.", ""), ("The one hundred twenty-fifth day.", ""), ("The twenty fifth.", "The 25th."), ("The one hundred eleventh.", ""), ("One hundred and five.", "105."),
    ] as [(String, String)] {
        let want = want.isEmpty && say != "Hmm." ? say : want      // empty = must stay as it was said
        for last in [false, true] {            // the preview, and the text that is typed
            let got = Polish.text(p.run(words(say), last: last))
            if got != want { bad += 1; print("WRONG\(last ? " (typed)" : "")  \(say)\n   got  \(got)\n  want  \(want)") }
        }
    }
    // Every pair of common words, next to every name: no pair of ordinary words may change, except inside a name of two words.
    let names = Set(["claude", "code", "wispr", "flow", "handy", "gemini", "web", "view"])
    let common = Set(((try? String(contentsOfFile: args.count > 2 ? args[2] : "/dev/null", encoding: .utf8)) ?? "").lowercased().split { !$0.isLetter }.map(String.init)).filter { !names.contains($0) && EnglishWords.contains($0) }.sorted()
    var pairs = 0, changed: [String] = []
    for a in common where "cpgatwhk".contains(a.first!) { for b in common where b != a {   // a doubled word is a stutter
        pairs += 1; let t = Polish.text(p.run(words("the \(a) \(b) now"))); if !t.contains("\(a) \(b)") && !t.contains(where: \.isNumber) { changed.append("\(a) \(b) → \(t)") } } }
    if pairs > 0 { print("\(pairs) pairs of ordinary words, \(changed.count) changed", changed.prefix(20)); if !changed.isEmpty { bad += 1 } }
    if let back = p.takenBack(words("Send it Monday. Bring cake. Scratch that. Bring pie.")), back.contains("cake") {} else { bad += 1; print("WRONG  what was taken back is not kept") }
    for t in ["The server server is down."] where p.takenBack(words(t)) != t { bad += 1; print("WRONG  doubled words that may be meant are not kept: \(t)") }
    for t in ["I I think so.", "It is in the the car."] where p.takenBack(words(t)) != nil { bad += 1; print("WRONG  a stutter needs no line in the history: \(t)") }
    if p.takenBack(words("Send it Monday.")) != nil { bad += 1; print("WRONG  nothing was taken back here") }
    let brand = [LiveTranscript.Word(text: "Pamance", start: 0, end: 0.5, confidence: 0.8), LiveTranscript.Word(text: "bon", start: 0.5, end: 0.9, confidence: 0.8)]
    if LiveTranscript.isNoise(brand, language: "en", known: ["pamance", "bon"]) { bad += 1; print("WRONG  dictionary word rejected as foreign noise") }
    // A model stuck in noise: the same sentence over and over. Someone who really repeats a sentence is kept.
    func again(_ n: Int, _ c: Float) -> [LiveTranscript.Word] { (0..<n).flatMap { _ in "I hope it is.".split(separator: " ").map { LiveTranscript.Word(text: String($0), start: 0, end: 0, confidence: c) } } }
    if !LiveTranscript.isNoise(again(3, 0.56), language: "en") || LiveTranscript.isNoise(again(2, 0.56), language: "en") || LiveTranscript.isNoise(again(4, 0.9), language: "en") { bad += 1; print("WRONG  a sentence repeated in noise") }
    let said = [1, 2, 3, 4, 5], loop = [9, 8] + said + said + said + said
    func cut(_ t: [Int], _ c: Float, _ s: Double) -> Range<Int>? { CoherePipeline.inventedLoop(t, t.map { _ in c }, seconds: s) }
    if cut(loop, 0.5, 9) != 2..<7 || cut(loop, 0.95, 9) != nil || cut(loop, 0.95, 2) != 2..<7 || cut(Array(loop.dropLast()), 0.5, 9) != nil
        || cut([7, 7, 7, 7, 7], 0.5, 9) != nil || cut(Array(repeating: 7, count: 10), 0.5, 9) != 0..<1 || cut([], 0.5, 9) != nil { bad += 1; print("WRONG  the model's endless loop") }
    for (w, yes) in [("cloud", true), ("family", true), ("running", true), ("zebras", true), ("a", true), ("webvue", false), ("pamence", false), ("clawd", false)] where EnglishWords.contains(w) != yes {
        bad += 1; print("WRONG  word list: \(w)")
    }
    var big = words(String(repeating: "so we are talking about the cloud and, um, web view again today ", count: 60))
    big += big
    let t = nowMs(); _ = p.run(big); print(String(format: "%d words polished in %.1f ms", big.count, nowMs() - t))

    // MARK: Wispr-grade smart edits, stutters, snippets, screen context, cursor formatting, edit auto-learning, Wispr SQLite import, transient-proof loudness
    var s2 = Settings()
    s2.dictionary = [DictionaryEntry(term: "Pamance"), DictionaryEntry(term: "Webvue")]
    s2.snippets = [
        SnippetEntry(trigger: "my email", expansion: "jane@example.com"),
        SnippetEntry(trigger: "cal link", expansion: "https://cal.com/jane/30min"),
    ]
    let p2 = Polish(settings: s2, extraTerms: ["CoherePipeline", "Antigravity", "IAM", "isEmpty", "isReady", "setUp", "forEach", "SignUp", "LogIn"])
    // Natural spoken self-corrections tested with zero-gap Cohere-style timestamps too
    func tightWords(_ s: String) -> [LiveTranscript.Word] {
        s.split(separator: " ").enumerated().map { (i, w) in
            let at = Double(i) * 0.25
            return LiveTranscript.Word(text: String(w), start: at, end: at + 0.25, confidence: 0.92)
        }
    }
    for (say, want) in [
        // Natural spoken self-corrections (with pauses AND zero-gap Cohere timestamps)
        ("Meet at 3, wait no, 4.", "Meet at 4."),
        ("Meet at 3, wait no, 4, and bring snacks.", "Meet at 4, and bring snacks."),
        ("Meet at 3, wait no, meet at 4.", "Meet at 4."),
        ("Call me on Monday. Wait no. Tuesday.", "Call me on Tuesday."),
        ("Call me on Monday, wait no Tuesday.", "Call me on Tuesday."),
        ("Let's book it for Friday, sorry no, Saturday.", "Let's book it for Saturday."),
        ("Meet me at three actually no four.", "Meet me at four."),
        ("Let's meet on Monday wait no Tuesday.", "Let's meet on Tuesday."),
        ("Ship it on Friday, or rather Monday morning.", "Ship it on Monday morning."),
        ("Send it to Bob, or rather to Alice.", "Send it to Alice."),
        ("Send it to Bob, actually no, send it to Alice.", "Send it to Alice."),
        ("Let's launch Monday, sorry no, Tuesday.", "Let's launch Tuesday."),
        ("Book two tickets, oops no, three tickets.", "Book three tickets."),
        ("Call him tomorrow, or rather, Friday.", "Call him Friday."),
        ("Open Chrome, no wait, open Safari.", "Open Safari."),
        ("Send it Monday. Bring cake. Never mind. bring pie.", "Send it Monday. Bring pie."),
        ("Meet at 3 pm, wait no, 4.", "Meet at 4 pm."),
        ("Meet on Monday morning, actually no, Tuesday.", "Meet on Tuesday."),
        ("The deadline is March 3, sorry, no, April 4.", "The deadline is April 4."),
        ("Call me at six thirty, wait no, seven.", "Call me at seven."),
        ("Send it to Bob. Wait, no, Alice.", "Send it to Alice."),
        ("Ask Bob Smith, actually no, Alice.", "Ask Alice."),
        ("Give it to my brother. Wait, no, my sister.", "Give it to my sister."),
        ("Delete the old branch, wait no, the new branch.", "Delete the new branch."),
        ("It's Monday, wait no, it's Tuesday.", "It's Tuesday."),
        ("Merge it into main. Wait, no, into staging.", "Merge it into staging."),
        ("Send it to Bob. Scratch that. Call Ann.", "Call Ann."),
        // A reply is not a replacement
        ("Send the email to Bob. Actually, no, don't.", "Send the email to Bob. Actually, no, don't."),
        ("Book it for Monday. Actually, no, let's wait.", "Book it for Monday. Actually, no, let's wait."),
        ("Delete the old branch. Wait, no, keep it.", "Keep the old branch."),
        ("Merge the pull request into main. Wait, no, not yet.", "Merge the pull request into main. Wait, no, not yet."),
        ("I thought the server was down. Wait, no, all good.", "I thought the server was down. Wait, no, all good."),
        ("She said the price was fine, sorry, no, too expensive.", "She said the price was fine, sorry, no, too expensive."),
        ("I sent it already. Wait, no, I didn't.", "I sent it already. Wait, no, I didn't."),
        ("Push my branch today. Sorry, no, my bad.", "Push my branch today. Sorry, no, my bad."),
        ("Restart the server. Wait, no, the server crashed.", "Restart the server. Wait, no, the server crashed."),
        ("Meet at 3. Wait, no, one second.", "Meet at 3. Wait, no, one second."),
        ("Call me on Monday. Wait, no, Tuesday works better.", "Call me on Monday. Wait, no, Tuesday works better."),
        ("Ship it now. Actually, no, stop.", "Ship it now. Actually, no, stop."),
        ("It is good. Wait, no, very good.", "It is good. Wait, no, very good."),
        ("Send it to Bob. Wait, no, please wait.", "Send it to Bob. Wait, no, please wait."),
        ("I lost my keys yesterday. Never mind. I found them this morning.", "I lost my keys yesterday. Never mind. I found them this morning."),
        ("We can go to Lisbon. Actually, no, everything is full.", "We can go to Lisbon. Actually, no, everything is full."),
        ("Tell Alice about it. Wait, no, never.", "Tell Alice about it. Wait, no, never."),
        ("Put it in the car. Wait, no, the car's broken.", "Put it in the car. Wait, no, the car's broken."),
        // Negative cases: ordinary speech and questions must NOT be damaged
        ("It's fine, never mind.", "It's fine, never mind."),
        ("It's fine. Never mind.", "It's fine. Never mind."),
        ("Oh, never mind.", "Oh, never mind."),
        ("Don't worry about it, never mind.", "Don't worry about it, never mind."),
        ("Thanks for asking. Sorry, no, I can't make it.", "Thanks for asking. Sorry, no, I can't make it."),
        ("Thanks for asking about the launch tomorrow. Sorry, no, I can't.", "Thanks for asking about the launch tomorrow. Sorry, no, I can't."),
        ("Thanks for asking about the launch, sorry, no, I can't.", "Thanks for asking about the launch, sorry, no, I can't."),
        ("Did they ship it? Sorry, no, they did not.", "Did they ship it? Sorry, no, they did not."),
        ("Wait, no, I didn't say that.", "Wait, no, I didn't say that."),
        ("Wait no one left early.", "Wait no one left early."),
        ("Never mind the weather today.", "Never mind the weather today."),
        ("Should we go or rather wait until tomorrow?", "Should we go or rather wait until tomorrow?"),
        ("We are at capacity, sorry, no more bookings.", "We are at capacity, sorry, no more bookings."),
        ("Take your time, actually, no rush.", "Take your time, actually, no rush."),
        ("Send it when you can, sorry, no rush.", "Send it when you can, sorry, no rush."),
        ("I told them, sorry, no refunds.", "I told them, sorry, no refunds."),
        ("The hotel is great, actually, no complaints.", "The hotel is great, actually, no complaints."),
        ("Thanks for waiting, sorry, no update yet.", "Thanks for waiting, sorry, no update yet."),
        ("I checked and, actually, no issues found.", "I checked and, actually, no issues found."),
        ("We could go to Lisbon, or rather stay home.", "We could stay home."),
        // Stutter collapse + valid English doubles, comma repeats, and repeated proper nouns preserved
        ("I I think the the app works for for me.", "I think the app works for me."),
        ("I think I think we should ship.", "I think we should ship."),
        ("He had had enough of that that day.", "He had had enough of that that day."),
        ("It is very very good, bye bye.", "It is very very good, bye bye."),
        ("She gave her her keys.", "She gave her her keys."),
        ("This is way way better.", "This is way way better."),
        ("It was super super good and a big big deal.", "It was super super good and a big big deal."),
        ("I told them many many times.", "I told them many many times."),
        ("He walked in in the morning.", "He walked in in the morning."),
        ("Turn it on on Monday.", "Turn it on on Monday."),
        ("Go go go!", "Go go go!"),
        ("I saw you, you looked great.", "I saw you, you looked great."),
        ("Call her, her mom.", "Call her, her mom."),
        ("Bora Bora and Duran Duran are great.", "Bora Bora and Duran Duran are great."),
        // Said twice after a pause, longer false starts, words broken off, and "I mean"
        ("I, I, I think we should go.", "I think we should go."),
        ("So I, so I was thinking.", "So I was thinking."),
        ("I want to build I want to build an app.", "I want to build an app."),
        ("Yeah, so I, I was, I was wondering if we can, if we can make the, the button bigger.", "Yeah, so I was wondering if we can make the button bigger."),
        ("I want to. I want to build an app.", "I want to build an app."),
        ("I'm, I'm not sure.", "I'm not sure."),
        ("The re- the redesign is done.", "The redesign is done."),
        ("I uh, I uh, I don't know.", "I don't know."),
        ("Is there a way, is there a way we can remove it?", "Is there a way we can remove it?"),
        ("We should, um, we should go.", "We should go."),
        ("Let's meet at five, I mean six.", "Let's meet at six."),
        ("Let's meet on Monday, no, Tuesday.", "Let's meet on Tuesday."),
        ("Send it to Bob, I mean Alice.", "Send it to Alice."),
        ("Let's meet at five, no, make that six.", "Let's meet at six."),
        ("Go step by step by step.", "Go step by step by step."),
        ("Again and again and again.", "Again and again and again."),
        ("It got darker and darker and then it rained.", "It got darker and darker and then it rained."),
        ("It was a long, long time ago.", "It was a long, long time ago."),
        ("No, no, no, don't do that.", "No, no, no, don't do that."),
        ("I know, I know, it's late.", "I know, I know, it's late."),
        ("Thank you, thank you so much.", "Thank you, thank you so much."),
        ("So do I, I think.", "So do I, I think."),
        ("I told you you could do it.", "I told you you could do it."),
        ("And so on and so on until it stops.", "And so on and so on until it stops."),
        ("Check it from time to time to see.", "Check it from time to time to see."),
        ("I like it, I mean, it's great.", "I like it, I mean, it's great."),
        ("I have two dogs, no cats.", "I have two dogs, no cats."),
        ("Do you want one? No, two.", "Do you want one? No, two."),
        ("The pre- and post-launch plan.", "The pre- and post-launch plan."),
        ("Work work work, all day.", "Work work work, all day."),
        ("I don't want to, I don't want it to look animated.", "I don't want to, I don't want it to look animated."),
        ("It's not five, no, six people came.", "It's not five, no, six people came."),
        ("Yeah. Yeah.", "Yeah. Yeah."),
        ("The thing is is that it works.", "The thing is that it works."),
        ("Call 555 555 1234.", "Call 555 555 1234."),
        // Voice snippets (multi-word, case-insensitive, punctuation preserved)
        ("Send it to my email.", "Send it to jane@example.com."),
        ("Here is my cal link for tomorrow.", "Here is my https://cal.com/jane/30min for tomorrow."),
        // Dynamic AX screen context terms (CamelCase/multi-word technical names work, while ordinary phrases never join into code terms/acronyms)
        ("Check coherepipeline and antigravity.", "Check CoherePipeline and Antigravity."),
        ("Check cohere pipeline now.", "Check CoherePipeline now."),
        ("I am heading out now.", "I am heading out now."),
        ("The glass is empty.", "The glass is empty."),
        ("Dinner is ready.", "Dinner is ready."),
        ("We set up the table.", "We set up the table."),
        ("For each of you.", "For each of you."),
        ("Please sign up and log in.", "Please sign up and log in."),
    ] as [(String, String)] {
        let got = Polish.text(p2.run(tightWords(say)))
        if got != want { bad += 1; print("WRONG  smart: \(say)\n   got  \(got)\n  want  \(want)") }
    }
    // Long low-confidence background chatter (> 10 words) must be rejected as noise; clean speech must pass
    let chatter = "Still we can add the coffee here to the cooked by a lot of".split(separator: " ").enumerated().map {
        LiveTranscript.Word(text: String($0.element), start: Double($0.offset) * 0.2, end: Double($0.offset + 1) * 0.2, confidence: 0.34)
    }
    if !LiveTranscript.isNoise(chatter, language: "en") { bad += 1; print("WRONG  long low-confidence chatter was NOT flagged as noise") }
    let cleanLong = chatter.map { LiveTranscript.Word(text: $0.text, start: $0.start, end: $0.end, confidence: 0.92) }
    if LiveTranscript.isNoise(cleanLong, language: "en") { bad += 1; print("WRONG  clean long speech was flagged as noise") }
    if p2.takenBack(words("Meet at 3, wait no, 4.")) == nil { bad += 1; print("WRONG  inline self-correction should record heard text") }

    // Screen context term extraction: technical/brand terms extracted, ordinary title words/ALL-CAPS/contractions excluded
    let extracted = ContextPolish.extractTerms(
        windowTitle: "CoherePipeline.swift — Visual Studio Code — Daily Standup — New Pull Request — Pamance Is Ready",
        surroundingText: "DO NOT PUSH ALL # TODO. Don't think It's ready, We're deploying Pamance on webvue.com using SwiftUI and AXUIElement with WER under 3%."
    )
    for req in ["CoherePipeline.swift", "Pamance", "webvue.com", "SwiftUI", "AXUIElement", "WER"] {
        if !extracted.contains(where: { $0.caseInsensitiveCompare(req) == .orderedSame }) {
            bad += 1; print("WRONG  extractTerms missed \(req) in \(extracted)")
        }
    }
    for forbid in ["Visual", "Studio", "Code", "Daily", "Standup", "New", "Pull", "Request", "DO", "NOT", "PUSH", "ALL", "TODO", "Don't", "It's", "We're", "Pamance Is"] {
        if extracted.contains(where: { $0.caseInsensitiveCompare(forbid) == .orderedSame }) {
            bad += 1; print("WRONG  extractTerms leaked ordinary word \(forbid) in \(extracted)")
        }
    }

    // Cursor-aware spacing & capitalization
    let preserve = Set(["pamance", "coherepipeline"])
    for (raw, before, after, trail, want) in [
        ("The app works", "Hello", "", true, " the app works "),
        ("The app works", "Hello ", "", true, "the app works "),
        ("The app works", "Hello. ", "", true, "The app works "),
        ("I think so", "Well ", "", true, "I think so "),
        ("Tuesday works", "Let's meet ", "", true, "Tuesday works "),
        ("API keys", "Check the ", "", true, "API keys "),
        ("Pamance works", "Open ", "", true, "Pamance works "),
        ("hello", "Say ", " world", true, "hello"),
        ("hello", "Say ", ".", true, "hello"),
        ("hello", "(", ")", true, "hello"),
        ("Please fix the build.", "> ", "", false, "Please fix the build."),
        ("Please check it.", "Wait… ", "", false, "Please check it."),
        ("Grace about the launch.", "Please tell ", "", false, "Grace about the launch."),
        ("Will to join tomorrow.", "Ask ", "", false, "Will to join tomorrow."),
        ("Fix the build.", "❯ ", "", false, "Fix the build."),
        ("Buy milk.", "* ", "", false, "Buy milk."),
        ("Buy milk.", "1) ", "", false, "Buy milk."),
        ("Next one.", "Done 🎉 ", "", false, "Next one."),
        ("The next part.", "He said “stop.” ", "", false, "The next part."),
        ("The next part.", "(It works.) ", "", false, "The next part."),
        ("Then it stops.", "It works (see above) ", "", false, "then it stops."),
    ] as [(String, String, String, Bool, String)] {
        let got = ContextPolish.formatForCursor(raw, before: before, after: after, trailingSpace: trail, preserveCase: preserve)
        if got != want { bad += 1; print("WRONG  cursor(\(raw) | \(before) | \(after))\n   got  '\(got)'\n  want  '\(want)'") }
    }

    // Wispr Flow read-only SQLite import + schema v1 migration
    let tmpHome = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("whisper-ultra-wispr-test-\(UUID().uuidString)")
    let wisprDir = tmpHome.appendingPathComponent("Library/Application Support/Wispr Flow")
    try! FileManager.default.createDirectory(at: wisprDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmpHome) }
    var db: OpaquePointer?
    if sqlite3_open(wisprDir.appendingPathComponent("flow.sqlite").path, &db) == SQLITE_OK, let db {
        let schema = """
        CREATE TABLE Dictionary (phrase TEXT, replacement TEXT, isSnippet INTEGER, observedSource TEXT, isDeleted INTEGER);
        INSERT INTO Dictionary VALUES ('Pamance', '', 0, 'Pemant', 0);
        INSERT INTO Dictionary VALUES ('tinyBack', '', 0, 'Back', 0);
        INSERT INTO Dictionary VALUES ('DeletedWord', '', 0, '', 1);
        INSERT INTO Dictionary VALUES ('my email', 'jane@example.com', 1, '', 0);
        INSERT INTO Dictionary VALUES ('huge snip', '\(String(repeating: "x", count: 550))', 1, '', 0);
        INSERT INTO Dictionary VALUES ('dead snip', 'nope', 1, '', 1);
        """
        sqlite3_exec(db, schema, nil, nil, nil)
        sqlite3_close(db)
    }
    // Missing and unreadable Wispr DB report explicit statuses instead of "already up to date"; unreadable leaves importedWispr false for retry
    var missingSet = Settings()
    if missingSet.importFromWisprFlow(home: tmpHome.appendingPathComponent("nonexistent")).status != .notInstalled {
        bad += 1; print("WRONG  missing Wispr DB did not report .notInstalled")
    }
    let badHome = tmpHome.appendingPathComponent("corrupt")
    let badWisprDir = badHome.appendingPathComponent("Library/Application Support/Wispr Flow")
    try! FileManager.default.createDirectory(at: badWisprDir, withIntermediateDirectories: true)
    try! Data("not-a-sqlite-db".utf8).write(to: badWisprDir.appendingPathComponent("flow.sqlite"))
    var corruptSet = Settings()
    let corruptRes = corruptSet.importFromWisprFlow(home: badHome)
    if corruptRes.status != .unreadable || corruptSet.importedWispr {
        bad += 1; print("WRONG  unreadable Wispr DB should return .unreadable and keep importedWispr=false: \(corruptRes), \(corruptSet.importedWispr)")
    }
    var detailSet = Settings()
    let detailRes = detailSet.importFromWisprFlow(home: tmpHome)
    if detailRes.status != .ok || detailRes.snippetsSkippedTooLong != 1 {
        bad += 1; print("WRONG  Wispr import did not report skipped over-long snippet: \(detailRes)")
    }
    let legacyJSON = #"{"model":"ultra","language":"en-US","schemaVersion":1,"imported":true}"#.data(using: .utf8)!
    var migrated = try! JSONDecoder().decode(Settings.self, from: legacyJSON)
    let didMigrate = migrated.migrateIfNeeded(home: tmpHome)
    if !didMigrate || migrated.model != .cohere2Nano || migrated.language != "en" || migrated.schemaVersion != Settings.currentSchemaVersion {
        bad += 1; print("WRONG  migration failed: \(migrated)")
    }
    // Existing Parakeet v3 user on a v3-only language (Swedish) must keep Parakeet v3 during migration
    let legacySvJSON = #"{"model":"v3","language":"sv","schemaVersion":1,"imported":true}"#.data(using: .utf8)!
    var migratedSv = try! JSONDecoder().decode(Settings.self, from: legacySvJSON)
    _ = migratedSv.migrateIfNeeded(home: tmpHome)
    if migratedSv.model != .v3 || migratedSv.language != "sv" || migratedSv.schemaVersion != Settings.currentSchemaVersion {
        bad += 1; print("WRONG  v3-only language migration overwrote model: \(migratedSv)")
    }
    if migrated.dictionary.first(where: { $0.term == "Pamance" })?.aliases != ["Pemant"] { bad += 1; print("WRONG  Wispr import missed Pamance/Pemant: \(migrated.dictionary)") }
    if migrated.dictionary.first(where: { $0.term == "tinyBack" })?.aliases.isEmpty != true { bad += 1; print("WRONG  Wispr import kept ordinary English alias 'Back': \(migrated.dictionary)") }
    if migrated.dictionary.contains(where: { $0.term == "DeletedWord" }) { bad += 1; print("WRONG  Wispr import included deleted word") }
    if migrated.snippets.count != 1 || migrated.snippets.first?.trigger != "my email" { bad += 1; print("WRONG  Wispr snippet import: \(migrated.snippets)") }

    // Transient-proof 90th-percentile soft-limiting loudness: a 200 ms (10-frame) 0.35 RMS café mug clatter
    // inside a noisy café (0.010 floor) must NOT starve a -37 dB whisper (0.014 RMS) of gain!
    var cafeWhisperClatter = (0..<48_000).map { i -> Float in
        if i >= 10_000 && i < 13_200 { return Float(sin(Double(i) * 0.25)) * 0.50 }     // 200 ms clatter (~0.35 RMS)
        return Float(sin(Double(i) * 0.1)) * (i < 24_000 ? 0.014 : 0.020)               // 0.010 floor + 0.014 whisper
    }
    Loudness.normalise(&cafeWhisperClatter)
    let boostedCafeWhisper = cafeWhisperClatter[28_000..<40_000].withUnsafeBufferPointer { Loudness.rms($0.baseAddress!, $0.count) }
    let clatterPeak = cafeWhisperClatter.map(abs).max() ?? 0
    if boostedCafeWhisper < 0.08 || clatterPeak > 1.0 {
        bad += 1; print("WRONG  200 ms cafe clatter starved -37 dB whisper: rms=\(boostedCafeWhisper), peak=\(clatterPeak)")
    }
    // Sparse Toggle recording (1 s normal speech + 10 s quiet floor) must not slam gain to 1000x
    var sparseToggle = (0..<16_000).map { i in Float(sin(Double(i) * 0.1)) * 0.10 }
        + (0..<160_000).map { _ in Float.random(in: -0.0005...0.0005) }
    Loudness.normalise(&sparseToggle)
    let noiseAfter = sparseToggle[32_000..<64_000].withUnsafeBufferPointer { Loudness.rms($0.baseAddress!, $0.count) }
    if noiseAfter > 0.005 {
        bad += 1; print("WRONG  sparse toggle recording slammed noise floor: rms=\(noiseAfter)")
    }
    // Pause-aligned Cohere windowing: completed prefix chunks stay deterministic as audio grows and trailing window stays <= 14 s
    let sb = SoundBuffer()
    var longAudio = [Float](repeating: 0, count: 54 * 16_000)
    for i in 0..<longAudio.count {
        longAudio[i] = (i / 16_000) % 5 == 0 ? 0.0002 : Float(sin(Double(i) * 0.1)) * 0.08
    }
    sb.append(longAudio)
    let long = SoundBuffer(); long.append((0..<250_123).map { _ in Float.random(in: -0.3...0.3) }); long.muted = [31_000..<33_500, 90_000..<120_000]
    for end in [100, 32_000, 64_001, 250_123, 300_000] where long.steps(to: end) != Loudness.steps(long.copy(0, end)) { bad += 1; print("WRONG  loudness in pieces is not the same as in one go, \(end)") }
    let r16 = LiveTranscript.coherePauseRanges(count: 16 * 16_000, sound: sb)
    let r32 = LiveTranscript.coherePauseRanges(count: 32 * 16_000, sound: sb)
    let r54 = LiveTranscript.coherePauseRanges(count: 54 * 16_000, sound: sb)
    let tailCount = r54.last?.count ?? 999_999
    let prefixStable = r16.count >= 2 && r32.first == r16.first && Array(r54.prefix(r32.count - 1)) == Array(r32.dropLast())
    if !prefixStable || tailCount > 14 * 16_000 {
        bad += 1; print("WRONG  coherePauseRanges not stable/bounded: r16=\(r16) r32=\(r32) r54=\(r54)")
    }

    // Short real phrases (2-3 words at >= 0.48 mean) pass, while 1-word scraps (< 0.55) and low-confidence chatter (< 0.48) stay blocked.
    let shortReal = [
        LiveTranscript.Word(text: "I", start: 0, end: 0.3, confidence: 0.374),
        LiveTranscript.Word(text: "don't", start: 0.3, end: 0.7, confidence: 0.569),
        LiveTranscript.Word(text: "know.", start: 0.7, end: 1.2, confidence: 0.652),
    ]
    if LiveTranscript.isNoise(shortReal, language: "en") { bad += 1; print("WRONG  real 3-word phrase 'I don't know.' was rejected as noise") }
    if !LiveTranscript.isNoise([LiveTranscript.Word(text: "What?", start: 0, end: 0.4, confidence: 0.509)], language: "en") { bad += 1; print("WRONG  1-word low-confidence scrap was not rejected") }
    let shortNoise = [
        LiveTranscript.Word(text: "This", start: 0, end: 0.3, confidence: 0.40),
        LiveTranscript.Word(text: "is", start: 0.3, end: 0.6, confidence: 0.42),
        LiveTranscript.Word(text: "it.", start: 0.6, end: 0.9, confidence: 0.44),
    ]
    if !LiveTranscript.isNoise(shortNoise, language: "en") { bad += 1; print("WRONG  3-word noise below 0.48 was not rejected") }

    // The green or red line at the top of the window.
    let mine = Version.Info(number: "1.9", build: "a")
    let localBuild = Version.Info(number: "1.5.1", build: "3.20261230.120000", commit: "abc1234")
    let versions: [(Version.State, Version.State, String)] = [
        (Version.state(running: mine, installed: mine, online: .success(mine)), .latest("1.9"), "same as GitHub"),
        (Version.state(running: mine, installed: mine, online: .success(.init(number: "1.10", build: "x"))), .outdated(have: "1.9", new: "1.10"), "1.10 is newer than 1.9"),
        (Version.state(running: mine, installed: nil, online: .success(.init(number: "1.8", build: "x"))), .latest("1.9"), "newer than GitHub"),
        (Version.state(running: mine, installed: .init(number: "1.9", build: "b"), online: .success(mine)), .reopen, "a newer build is installed"),
        (Version.state(running: mine, installed: mine, online: .failure(.init("no internet"))), .unknown(have: "1.9", why: "no internet"), "never green without an answer"),
        (Version.state(running: .init(number: "1.5", build: "2.20261230.120000"), installed: .init(number: "1.5", build: "2.20261230.120000"), online: .success(.init(number: "1.5", build: "3")), isRelease: false), .outdated(have: "1.5 (2.20261230.120000)", new: "1.5 (3)"), "newer build on same version"),
        (Version.state(running: localBuild, installed: localBuild, online: .success(.init(number: "1.5.1", build: "3")), isRelease: false), .local("1.5.1 · abc1234"), "local source build does not claim release latest"),
    ]
    for (got, want, what) in versions where got != want { print("WRONG   version, \(what): \(got)"); bad += 1 }
    let old = Version.State.outdated(have: "1.9", new: "1.10")
    let steps: [(Version.State, Double, Bool, Version.Step)] = [
        (.checking, .infinity, false, .look), (.latest("1.9"), 60, true, .wait), (.latest("1.9"), 22_000, false, .look), (.unknown(have: "1.9", why: ""), 60, true, .wait), (.unknown(have: "1.9", why: ""), 4000, false, .look),
        (.failed(""), 60, true, .wait), (.failed(""), 4000, true, .look), (old, 60, false, .wait), (old, 60, true, .update), (.updating, 90_000, true, .wait), (.reopen, 60, false, .wait), (.reopen, 60, true, .reopen),
    ]
    for (s, t, away, want) in steps where Version.next(s, asked: t, away: { away }) != want { print("WRONG   updating by itself: \(s) after \(t) s, away \(away)"); bad += 1 }
    if Version.Info(plist: Data("<html>404</html>".utf8)) != nil { print("WRONG   version: a web page is not a version"); bad += 1 }
    print(bad == 0 ? "rules: all right" : "rules: \(bad) wrong"); exit(bad == 0 ? 0 : 1)

case "lists":           // lists <file>: which lines of a text would be written as lists
    let p = Polish(settings: Settings()); var n = 0, found = 0
    for line in (try! String(contentsOfFile: args[2], encoding: .utf8)).split(separator: "\n") {
        n += 1
        if let l = p.list(p.run(words(String(line)), last: true)) { found += 1; print("\(line)\n>>>\n\(l)\n") }
    }
    print("\(found) of \(n) lines became lists")
case "polish":          // every line of the input, cleaned up the way it would be typed
    while let l = readLine() {
        let w = l.split(separator: " ").enumerated().map { LiveTranscript.Word(text: String($0.element), start: Double($0.offset) * 0.25, end: Double($0.offset + 1) * 0.25, confidence: 0.92) }
        let p = Polish(settings: Settings()), t = p.run(w, last: true)
        print((p.list(t) ?? Polish.text(t)).replacingOccurrences(of: "\n", with: " ⏎ "))
    }
case "beginnings":      // the preview ends at any word: every beginning of every line, the way it is shown and the way it would be typed
    setvbuf(stdout, nil, _IONBF, 0)
    var many = 0
    while let l = readLine() {
        print(l)                // the last one printed is the one that ended it
        let w = l.split(separator: " ").enumerated().map { LiveTranscript.Word(text: String($0.element), start: Double($0.offset) * 0.25, end: Double($0.offset + 1) * 0.25, confidence: 0.92) }
        var set = Settings(); let p = Polish(settings: set); set.removeFillers = false; let q = Polish(settings: set)
        for n in 1...max(1, w.count) where n <= w.count {
            for end in ["", ".", ",", "?"] {
                var x = Array(w[max(0, n - 60)..<n]); x[x.count - 1].text = x[x.count - 1].text.trimmingCharacters(in: [",", ".", "?"]) + end
                _ = p.run(x, last: false); let t = p.run(x, last: true); _ = p.list(t); _ = p.takenBack(x); many += 1
                if end == "" { let t = q.run(x, last: true); _ = q.list(t) }
            }
        }
    }
    print("beginnings: \(many), all right")
case "live":
    let items = try JSONDecoder().decode([Item].self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
    let n = Int(args[3])!, engine = SpeechEngine(), mic = Player()
    var s = Settings(); s.keepMicReady = 0
    if args.count > 4 { s.dictionary = args[4].split(separator: ",").map { DictionaryEntry(term: String($0)) } }
    let d = Dictation(engine: engine, mic: mic, settings: s)
    if args.count > 5 { d.listen(for: args[5].split(separator: ",").map(String.init)) }       // words of one's own
    let ready = DispatchSemaphore(value: 0)
    engine.onState = { if $0 == .ready { ready.signal() } else { print("model:", $0) } }
    engine.prepare(s); ready.wait(); engine.onState = nil
    var waits: [Double] = [], firsts: [Double] = [], reused = 0
    let step = max(1, items.count / n)
    for i in stride(from: 0, to: items.count, by: step) {
        let it = items[i]; mic.sound = load(it.path)
        let done = DispatchSemaphore(value: 0); var text = "", shown = 0, first = 0.0, pressed = 0.0
        d.onEvent = { e, _ in
            switch e {
            case .words(let w): shown += 1; if first == 0, !w.isEmpty { first = nowMs() - pressed }
            case .finished(let r): text = r.text; if r.recording == nil || r.raw.isEmpty { print("WRONG  the recording is not kept") }; waits.append(r.readyAt - r.releasedAt); reused += r.reused ? 1 : 0; done.signal()
            case .unsure(let r): text = "UNSURE " + r.text; done.signal()
            case .nothingHeard: text = "(nothing)"; done.signal()
            case .problem(let p): text = "PROBLEM " + p; done.signal()
            default: break
            }
        }
        pressed = nowMs(); d.keyDown(pressed)
        // Let go right after the last word on odd rounds, after a short breath on even ones.
        usleep(UInt32((Double(mic.sound.count) / 16_000 + (i / step % 2 == 0 ? 0.0 : 0.6)) * 1e6))
        d.keyUp(nowMs()); done.wait()
        if first > 0 { firsts.append(first) }
        print(String(format: "%5.0f ms  %2d previews  %@ | %@", waits.last ?? -1, shown, it.cond, text))
        usleep(100_000)
    }
    waits.sort(); firsts.sort()
    print(String(format: "key up → text: median %.0f ms, 90%% %.0f ms, worst %.0f ms | first words on screen %.0f ms after key down | preview reused %d of %d | memory %.0f MB",
                 waits[waits.count / 2], waits[waits.count * 9 / 10], waits.last!, firsts.isEmpty ? 0 : firsts[firsts.count / 2], reused, waits.count, Memory.footprintMB()))
    exit(0)

case "again":
    // Let go, then press again 40 ms later, in the middle of a talk: nothing may be lost, and the texts come in order.
    // Then: Escape, a shortcut during a hands-free talk, a test that is cancelled, a real one started during a test.
    let items = try JSONDecoder().decode([Item].self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
    let engine = SpeechEngine(), mic = Player(), s = Settings(), ready = DispatchSemaphore(value: 0)
    engine.onState = { if $0 == .ready { ready.signal() } }
    engine.prepare(s); ready.wait(); engine.onState = nil
    let d = Dictation(engine: engine, mic: mic, settings: s), lock = NSLock()
    nonisolated(unsafe) var log: [String] = []
    d.onEvent = { e, a in
        let t: String? = switch e {
        case .started: a.test ? "test" : "started"; case .finished(let r): (a.test ? "tested " : "text ") + (a.recording ? "(while recording) " : "") + r.text + (r.missing.map { " [\($0)]" } ?? "")
        case .unsure(let r): "unsure " + r.text; case .nothingHeard: "nothing"; case .cancelled: "cancelled"; case .problem(let p): "PROBLEM " + p; default: nil }
        if let t { lock.withLock { log.append(t) } }
    }
    func take() -> [String] { lock.withLock { defer { log = [] }; return log } }
    func ms(_ n: Int) { usleep(UInt32(n) * 1000) }
    var bad = 0
    func expect(_ ok: Bool, _ what: String, _ got: [String]) { print(ok ? "ok     " : "WRONG  ", what, got); if !ok { bad += 1 } }
    let long = items.first { $0.dur > 9 && $0.dur < 14 }!
    mic.sound = load(long.path) + [Float](repeating: 0, count: 48_000)
    print("said:", long.ref)
    d.keyDown(nowMs()); ms(4000); d.keyUp(nowMs()); ms(40); d.keyDown(nowMs()); ms(Int(long.dur * 1000) - 3800); d.keyUp(nowMs()); ms(1500)
    var got = take()
    expect(got.count == 4 && got[0] == "started" && got[1] == "started" && got[2].hasPrefix("text (while recording) ") && got[3].hasPrefix("text "), "pressed again at once: two texts, in order", got)
    mic.rewind(); d.keyDown(nowMs()); ms(1500); d.cancel(); ms(600); got = take()
    expect(got == ["started", "cancelled"], "Escape", got)
    mic.rewind(); d.keyDown(nowMs()); ms(50); d.keyUp(nowMs()); ms(2500); d.keyDown(nowMs()); d.wasShortcut(); ms(20); d.keyUp(nowMs()); ms(1200); got = take()
    expect(got.first == "started" && !got.contains("cancelled") && got.count == 2, "a shortcut with the same key never throws a hands-free talk away", got)
    d.keyDown(nowMs()); d.wasShortcut(); d.keyUp(nowMs()); ms(300); got = take()
    expect(got == ["started", "cancelled"], "⌥E alone is not speech", got)
    d.startTest(); ms(1200); d.cancel(); ms(300); mic.rewind(); d.keyDown(nowMs()); ms(3000); d.keyUp(nowMs()); ms(1200); got = take()
    expect(got.count == 4 && got[0] == "test" && got[1] == "cancelled" && got[2] == "started" && got[3].hasPrefix("text "), "a cancelled test leaves the next dictation alone", got)
    d.startTest(); ms(800); mic.rewind(); d.keyDown(nowMs()); ms(3000); d.keyUp(nowMs()); ms(1200); got = take()
    expect(got.count == 4 && got[1] == "cancelled" && got[3].hasPrefix("text "), "the key during a test starts a real dictation", got)
    mic.rewind(); d.startTest(); ms(2500); d.finishTest(); ms(1200); got = take()
    expect(got.count == 2 && got[1].hasPrefix("tested "), "a test gives its words to the test", got)
    mic.rewind(); d.keyDown(nowMs()); ms(3000); d.microphoneLost("test"); ms(800); d.keyUp(nowMs()); ms(200); got = take()
    expect(got.count == 2 && got[1].hasPrefix("text ") && got[1].hasSuffix("is missing.]"), "the microphone goes away: the words so far, and it says that the rest is missing", got)
    // Unload timer racing with a dictation: unload skips while active, and even a forced unload mid-dictation recovers and clears isActive.
    mic.rewind(); d.keyDown(nowMs()); ms(100); engine.unload(unless: { d.isActive.load(ordering: .relaxed) }); ms(2400); d.keyUp(nowMs()); ms(1200); got = take()
    expect(got.count == 2 && got[1].hasPrefix("text ") && engine.state == .ready && !d.isActive.load(ordering: .relaxed), "unload skips while dictating", got)
    mic.rewind(); d.keyDown(nowMs()); ms(100); engine.unload(); ms(2400); d.keyUp(nowMs()); ms(2000); got = take()
    expect(got.count == 2 && got[1].hasPrefix("text ") && !d.isActive.load(ordering: .relaxed), "forced unload mid-dictation still finishes and clears isActive", got)
    print(bad == 0 ? "key: all right" : "key: \(bad) wrong"); exit(bad == 0 ? 0 : 1)

case "isolate":         // isolate <manifest> <folder> <key.wav> [key for whispers]: only the voice in the key, as 000.wav, 001.wav, …
    let items = try JSONDecoder().decode([Item].self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
    let model = try Isolator(), keys = try args[4...].map { try model.key(Isolator.loudest(load($0))) }
    try FileManager.default.createDirectory(atPath: args[3], withIntermediateDirectories: true)
    let pure = ProcessInfo.processInfo.environment["PURE"] != nil
    var spent = 0.0, last: [Double] = [], all = 0.0
    for (i, it) in items.enumerated() {
        let x = load(it.path), s = Isolator.Stream(model, it.cond.hasPrefix("whisper") ? keys.last! : keys[0]), t = nowMs()
        var y: [Float] = [], blend = Blend()
        func mix(_ new: [Float], last: Bool = false) { if pure { y += new; return }; let z = blend.add(new, last: last) { Array(x[$0..<$1]) }; y = y.prefix(z.from) + z.sound }
        for a in stride(from: 0, to: x.count, by: 4000) { mix(try s.push(Array(x[a..<min(a + 4000, x.count)]))) }
        let r = nowMs(); mix(try s.rest(), last: true)
        last.append(nowMs() - r); spent += nowMs() - t; all += Double(x.count) / 16
        precondition(y.count == x.count)
        let f = try AVAudioFile(forWriting: URL(fileURLWithPath: String(format: "%@/%03d.wav", args[3], i)), settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false], commonFormat: .pcmFormatFloat32, interleaved: false)
        let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(y.count))!; b.frameLength = b.frameCapacity
        for i in y.indices { b.floatChannelData![0][i] = max(-1, min(1, y[i])) }
        try f.write(from: b)
    }
    print(String(format: "%.0f s of sound, %.2f of real time, the end takes %.0f ms (longest %.0f), memory %.0f MB", all / 1000, spent / all, last.sorted()[last.count / 2], last.max()!, Memory.footprintMB()))
case "once":            // once <manifest> <out>: every recording read in one go
    let items = try JSONDecoder().decode([Item].self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
    let engine = SpeechEngine(), ready = DispatchSemaphore(value: 0)
    engine.onState = { if $0 == .ready { ready.signal() } }
    var with = Settings(); with.hardware = ProcessInfo.processInfo.environment["HARDWARE"].flatMap(Hardware.init) ?? .auto
    engine.prepare(with); ready.wait()
    struct Row: Codable { let cond: String, path: String, ref: String, hyp: String, conf: Float, ms: Double, dur: Double, words: [LiveTranscript.Word] }
    var rows: [Row] = []
    for it in items {
        let x = load(it.path)
        rows.append(try engine.thread.sync {
            let b = SoundBuffer(), t = LiveTranscript(recognizer: engine.engineForChecks!, sound: b); b.append(x)
            let s = nowMs(), w = try t.pass(to: x.count, final: true)
            return Row(cond: it.cond, path: it.path, ref: it.ref, hyp: Polish.text(w), conf: w.isEmpty ? 0 : w.reduce(0) { $0 + $1.confidence } / Float(w.count), ms: nowMs() - s, dur: it.dur, words: w)
        })
    }
    try JSONEncoder().encode(rows).write(to: URL(fileURLWithPath: args[3]))
    exit(0)
case "together":        // together <filtered manifest> <original manifest> <out>: the same recordings, every one read in one go from both
    func items(_ p: String) throws -> [Item] { try JSONDecoder().decode([Item].self, from: Data(contentsOf: URL(fileURLWithPath: p))) }
    let filtered = try items(args[2]), originals = try items(args[3])
    guard filtered.count == originals.count else { print("not the same recordings"); exit(1) }
    let engine = SpeechEngine(), ready = DispatchSemaphore(value: 0)
    engine.onState = { if $0 == .ready { ready.signal() } }
    engine.prepare(Settings()); ready.wait()
    struct Row: Codable { let cond: String, path: String, ref: String, hyp: String, conf: Float, ms: Double, dur: Double }
    var rows: [Row] = []
    for (f, o) in zip(filtered, originals) {
        let a = SoundBuffer(), b = SoundBuffer(); a.append(load(f.path)); b.append(load(o.path))
        rows.append(try engine.thread.sync {
            let t = LiveTranscript(recognizer: engine.engineForChecks!, sound: a), s = nowMs(); t.original = b
            let w = try t.pass(to: a.count, final: true)
            return Row(cond: f.cond, path: f.path, ref: f.ref, hyp: Polish.text(w), conf: w.isEmpty ? 0 : w.reduce(0) { $0 + $1.confidence } / Float(w.count), ms: nowMs() - s, dur: f.dur)
        })
    }
    try JSONEncoder().encode(rows).write(to: URL(fileURLWithPath: args[4]))
    print(String(format: "memory %.0f MB", Memory.footprintMB()))
    exit(0)
case "own-words":
    // own-words <manifest> <out>: every recording is read without and with the words found in the other recordings of the same person.
    let items = try JSONDecoder().decode([Item].self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
    let engine = SpeechEngine(), ready = DispatchSemaphore(value: 0)
    engine.onState = { if $0 == .ready { ready.signal() } }
    engine.prepare(Settings()); ready.wait()
    struct Row: Codable { let cond: String, path: String, ref: String, before: String, after: String, own: [String] }
    var rows: [Row] = []
    func hear(_ path: String, _ own: [String]) throws -> [LiveTranscript.Word] {
        let x = load(path)
        return try engine.thread.sync {
            let b = SoundBuffer(); b.append(x)
            return try LiveTranscript(recognizer: engine.engineForChecks!, sound: b, hints: own.isEmpty ? nil : engine.hints(Settings(), own: own)).pass(to: x.count, final: true)
        }
    }
    for (who, mine) in Dictionary(grouping: items, by: \.cond).sorted(by: { $0.key < $1.key }) {
        let notes = try mine.map { VoiceNote(id: UUID(), date: Date(), seconds: $0.dur, text: "", raw: try hear($0.path, []), language: "en", model: "") }
        for (i, it) in mine.enumerated() {
            let own = OwnWords.find(notes.enumerated().filter { $0.offset != i }.map(\.element)), was = Polish.text(notes[i].raw)
            rows.append(Row(cond: who, path: it.path, ref: it.ref, before: was, after: own.isEmpty ? was : Polish.text(try hear(it.path, own)), own: own))
        }
        try JSONEncoder().encode(rows).write(to: URL(fileURLWithPath: args[3]))
        print(who, mine.count, OwnWords.find(notes))
    }
    exit(0)
case "long":
    // Long talks made of many clips. Grows them like a live recording (0.7 s at a time) and writes the results for scoring.
    let items = try JSONDecoder().decode([Item].self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
    let engine = SpeechEngine(), ready = DispatchSemaphore(value: 0)
    engine.onState = { if $0 == .ready { ready.signal() } }
    engine.prepare(Settings()); ready.wait()
    struct Row: Codable { let cond: String, path: String, ref: String, hyp: String, ms: Double, dur: Double }
    var rows: [Row] = []
    for it in items {
        let x = load(it.path); var looks = 0
        let row: Row = try engine.thread.sync {
            let b = SoundBuffer(), t = LiveTranscript(recognizer: engine.engineForChecks!, sound: b)
            if args.contains("trace") { t.trace = { print($0) } }
            var at = 0, worst = 0.0
            while at < x.count {
                let to = min(x.count, at + 11_200)
                b.append(Array(x[at..<to])); at = to
                let s = nowMs(); try t.pass(to: at, final: false); worst = max(worst, nowMs() - s)
            }
            let s = nowMs()
            let w = try t.pass(to: x.count, final: true); looks = t.secondLooks
            return Row(cond: it.cond, path: it.path, ref: it.ref, hyp: Polish.text(w), ms: nowMs() - s, dur: it.dur)
        }
        rows.append(row)
        print(String(format: "%@ %.0f s, last pass %.0f ms, second looks %d", it.cond, it.dur, row.ms, looks))
    }
    try JSONEncoder().encode(rows).write(to: URL(fileURLWithPath: args[3]))
    exit(0)
case "names":
    // The whole test set with a dictionary: names must be found and ordinary words must stay. Same path as a final pass.
    let items = try JSONDecoder().decode([Item].self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
    var s = Settings(); s.dictionary = args[4].split(separator: ",").map { DictionaryEntry(term: String($0)) }
    let engine = SpeechEngine(), ready = DispatchSemaphore(value: 0), polish = Polish(settings: s)
    engine.onState = { if $0 == .ready { ready.signal() } }
    engine.prepare(s); ready.wait()
    struct Out: Codable { let cond: String, path: String, ref: String, hyp: String, ms: Double, dur: Double, conf: Float, noise: Bool }
    var out: [Out] = []
    // args[5] "off": without listening for the names, to compare. args[6]: words on the screen.
    let hints = args.count > 5 && args[5] == "off" ? nil : engine.hints(s, screen: args.count > 6 ? args[6].split(separator: ",").map(String.init) : [])
    for it in items {
        let x = load(it.path)
        out.append(try engine.thread.sync {
            let b = SoundBuffer(); b.append(x)
            let t = LiveTranscript(recognizer: engine.engineForChecks!, sound: b, hints: hints), s = nowMs()
            let w = try t.pass(to: x.count, final: true)
            let c = w.isEmpty ? 0 : w.map(\.confidence).reduce(0, +) / Float(w.count)
            return Out(cond: it.cond, path: it.path, ref: it.ref, hyp: Polish.text(polish.run(w)), ms: nowMs() - s, dur: it.dur, conf: c, noise: LiveTranscript.isNoise(w, language: "en"))
        })
    }
    try JSONEncoder().encode(out).write(to: URL(fileURLWithPath: args[3]))
    exit(0)
case "hints":
    // Spoken by the Mac's own voices: listed names are found, and words that only sound like them stay.
    let engine = SpeechEngine(), ready = DispatchSemaphore(value: 0)
    var s = Settings(); s.dictionary = ["Pamance", "Webvue", "Supabase", "Vercel", "Keflavik", "Claude", "Whisper Ultra", "handy", "someone@example.com"].map { DictionaryEntry(term: $0) }
    guard SpeechEngine.isDownloaded(s.model) else { print("hints: the speech model is not on this Mac, skipped"); exit(0) }
    engine.onState = { if $0 == .ready { ready.signal() } }
    NeuralEngine.reset(for: s.model)       // this tool's own note that the Mac was very busy a while ago
    engine.prepare(s); ready.wait(); engine.settle(1500)       // the processor, which steps in after an update, hears one of these names less surely
    let hints = try engine.thread.sync { engine.hints(s, screen: ["Okonkwo"]) }
    let polish = Polish(settings: s)
    var bad = 0, none = Settings(); none.dictionary = []
    let empty = try engine.thread.sync { engine.hints(none) }
    if hints == nil || empty != nil { print("WRONG  the list of names"); bad += 1 }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("whisper-ultra-hints-\(getpid())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    for (said, want) in [("Send the Pamance invoice to Claude.", "Pamance"), ("Did the Pamance deploy finish?", "Pamance"), ("We host it on Supabase now.", "Supabase"),
                         ("Push it to Vercel after lunch.", "Vercel"), ("Book a table in Keflavik for two.", "Keflavik"), ("Send Okonkwo the slides.", "Okonkwo"),
                         ("The famous invoice was never paid.", ""), ("He became famous very quickly.", ""), ("The view from the web was nice.", ""),
                         ("A soup base needs salt and time.", ""), ("The versatile actor left early.", ""), ("Clouds are forming over the hills.", ""), ("Give me a hand with this.", "")] {
        let f = dir.appendingPathComponent("a.wav"), p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/say"); p.arguments = ["-v", "Daniel", "-o", f.path, "--data-format=LEI16@16000", said]
        try p.run(); p.waitUntilExit()
        let x = load(f.path)
        func typed(_ t: String) -> String { Polish.text(polish.run(t.split(separator: " ").map { LiveTranscript.Word(text: String($0), start: 0, end: 0, confidence: 1) })) }
        func hear(_ h: CohereHints?) throws -> (String, Double) {
            try engine.thread.sync {
                let b = SoundBuffer(); b.append(x)
                let t = nowMs()
                return (try LiveTranscript(recognizer: engine.engineForChecks!, sound: b, hints: h).pass(to: x.count, final: true).map(\.text).joined(separator: " "), nowMs() - t)
            }
        }
        let (plain, a) = try hear(nil), (got, b) = try hear(hints)
        // The rules after the model get a second chance at a name; words that only sound alike must survive those too.
        let ok = want.isEmpty ? typed(got) == plain : typed(got).contains(want)
        if !ok { bad += 1 }
        print(ok ? "ok     " : "WRONG  ", typed(got), got == plain ? "" : "(without the list: \(plain))", String(format: "%.0f → %.0f ms", a, b))
    }
    // In a loud place the filter spoilt a second of it. The recording itself still has that second, and both are read together. Somebody else who
    // talks there afterwards, and who was left out by the filter, stays out.
    do {
        func speak(_ voice: String, _ text: String) throws -> [Float] {
            let f = dir.appendingPathComponent("b.wav"), p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/say"); p.arguments = ["-v", voice, "-o", f.path, "--data-format=LEI16@16000", text]
            try p.run(); p.waitUntilExit(); return load(f.path)
        }
        let said = "Please send the Pamance invoice to the landlord, and ask the gardener about the yellow flowers."
        let whole = try speak("Samantha", said), stranger = try speak("Daniel", "My sister bought three green chairs at the market."), from = whole.count * 30 / 100
        var spoilt = whole; for i in from..<from + 16_000 { spoilt[i] = whole[from + 15_999 - (i - from)] }        // backwards
        let a = SoundBuffer(), b = SoundBuffer(); a.append(spoilt + stranger.map { $0 * 0.001 }); b.append(whole + stranger)
        func words(_ t: [LiveTranscript.Word]) -> Set<String> { Set(t.flatMap { $0.text.lowercased().split { !$0.isLetter }.map(String.init) }) }
        let want = Set(said.lowercased().split { !$0.isLetter }.map(String.init)), theirs: Set = ["sister", "bought", "chairs", "market"]
        let (alone, preview, owed, both, kept) = try engine.thread.sync {
            let t = LiveTranscript(recognizer: engine.engineForChecks!, sound: a, hints: hints), one = words(try t.pass(to: a.count, final: true))
            let u = LiveTranscript(recognizer: engine.engineForChecks!, sound: a, hints: hints); u.original = b
            let early = words(try u.pass(to: a.count, final: false)), owed = !u.isComplete(at: a.count)
            return (one, early, owed, words(try u.pass(to: a.count, final: true)), u.readTo == a.count)
        }
        let back = !alone.isSuperset(of: want) && both.isSuperset(of: want), out = both.isDisjoint(with: theirs), final = preview == alone && owed && kept
        for (ok, what) in [(back, "what the filter spoilt comes back from the recording"), (out, "somebody else it left out stays out"), (final, "a preview is not taken for the last reading")] {
            if !ok { bad += 1 }
            print(ok ? "ok     " : "WRONG  ", what, ok ? "" : "– alone \(alone.sorted()), together \(both.sorted()), \(owed) \(kept)")
        }
    }
    print(bad == 0 ? "names: all right" : "names: \(bad) wrong"); try? FileManager.default.removeItem(at: dir); exit(bad == 0 ? 0 : 1)
case "blank":
    // How often each way of looking misses speech that another way does find.
    let items = try JSONDecoder().decode([Item].self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
    let engine = SpeechEngine(), ready = DispatchSemaphore(value: 0)
    engine.onState = { if $0 == .ready { ready.signal() } }
    engine.prepare(Settings()); ready.wait()
    var n = 0, blank: [FastTdt.Look: Int] = [:], thin: [FastTdt.Look: Int] = [:], total: [FastTdt.Look: Int] = [:], rescued: [FastTdt.Look: Int] = [:], normalBlank = 0
    var byLength: [Int: (Int, Int)] = [:]
    for it in items {
        let x = load(it.path)
        var start = 0, k = 0
        while start + 16_000 * 12 < x.count {
            let len = [41_000, 73_300, 108_100, 139_000, 178_000][k % 5]; k += 1
            var y = Array(x[start..<(start + len)]); Loudness.normalise(&y); start += 41_111
            let counts: [FastTdt.Look: Int] = try engine.thread.sync {
                guard case .parakeet(let f) = engine.engineForChecks else { return [:] }
                var c: [FastTdt.Look: Int] = [:]
                if args.count > 3 {
                    // Compare lengths of the silence in front: 2, 4, 8 steps, shown under the names full, lead, hiss.
                    for (l, steps) in [(FastTdt.Look.normal, 0), (.full, 2), (.lead, 4), (.hiss, 8)] {
                        FastTdt.leadSteps = steps; c[l] = try f.transcribe(y, look: .lead).count
                    }
                    return c
                }
                for l in FastTdt.Look.allCases { c[l] = try f.transcribe(y, look: l).count }
                return c
            }
            n += 1
            let most = counts.values.max()!
            for (l, c) in counts { total[l, default: 0] += c; if c == 0, most > 3 { blank[l, default: 0] += 1 } else if c * 10 < most * 7 { thin[l, default: 0] += 1 } }
            byLength[len, default: (0, 0)].0 += 1
            if counts[.normal]! * 10 < most * 7 { normalBlank += 1; byLength[len]!.1 += 1; for (l, c) in counts where c * 10 >= most * 8 { rescued[l, default: 0] += 1 } }
        }
    }
    print("windows \(n), normal misses \(normalBlank), by length \(byLength.sorted { $0.key < $1.key }.map { "\($0.key / 1600)ds \($0.value.1)/\($0.value.0)" })")
    for l in FastTdt.Look.allCases { print(l.rawValue, "blank", blank[l] ?? 0, "thin", thin[l] ?? 0, "pieces", total[l] ?? 0, "rescues", rescued[l] ?? 0) }
    exit(0)
case "mic":
    // How long the real microphone takes to start. Keeps nothing, and never asks for permission.
    guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { print("microphone: not allowed for this program, skipped"); exit(0) }
    let m = Microphone(); print("devices:", Microphone.devices().map(\.name))
    let which = args.count > 2 ? args[2] : Settings.builtInMic
    m.prepare([which]); usleep(500_000)
    for round in 1...5 {
        let first = DispatchSemaphore(value: 0); var got = 0, late = 0.0, level: Float = 0; let t = nowMs()
        m.onSound = { p, stamp in if got == 0 { first.signal() }; got += p.count; late = nowMs() - stamp; level = max(level, Loudness.rms(p.baseAddress!, p.count)) }
        m.start([which]) { r in if case .failure(let e) = r { print("failed:", e.localizedDescription) } }
        if first.wait(timeout: .now() + 3) == .timedOut { print("no sound in 3 s"); continue }
        let on = nowMs() - t; usleep(1_000_000)
        print(String(format: "round %d: first sound after %.0f ms, %d samples in the next second, newest sample %.0f ms old, level %.5f", round, on, got, late, level))
        m.stop(); usleep(round == 3 ? 6_000_000 : 400_000)
    }
    exit(0)
case "languages": try LanguageCheck.run(args.count > 2 ? args[2] : nil)
case "learn": LearnCheck.run()
case "chinese": ChineseCheck.run()
case "characters": ChineseCheck.measure(CommandLine.arguments[2])
case "texts": ChineseCheck.texts(args.count > 2 ? args[2] : "Sources")
case "volume": LearnCheck.volume()
case "voice": try VoiceCheck.run(args.count > 2 && args[2] == "2" ? 2 : 1)
case "own": try ownCheck(args[2], args[3], args[4])
case "own-live": try ownLive(args[2], args[3], args.count > 4); exit(0)
case "loud": try loudLive(args[2], args[3], args[4]); exit(0)
case "mine", "talk":
    // mine | talk <wav> <language> <text file> …
    func ready(_ s: Settings) -> SpeechEngine {
        let e = SpeechEngine(), done = DispatchSemaphore(value: 0)
        e.onState = { if $0 == .ready { done.signal() } }
        e.prepare(s); done.wait(); return e
    }
    if args[1] == "mine" { LearnCheck.mine(ready) }
    let e = ready(Settings())
    for i in stride(from: 2, to: args.count - 2, by: 3) { LearnCheck.talk(e, load(args[i]), args[i + 1], (try? String(contentsOfFile: args[i + 2], encoding: .utf8)) ?? "") }
    exit(0)
default: print("rules | learn | chinese | texts | voice | own | own-live | volume | mine | talk | live | again | long | names | hints | blank | mic")
}
