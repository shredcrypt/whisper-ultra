import XCTest

/// Uses the keyboard as a person would, in the app's own text field.
@MainActor final class PhoneTests: XCTestCase {
    let app = XCUIApplication(), settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
    override func setUp() { continueAfterFailure = false }

    func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    func tapRow(_ label: String) {
        let row = settings.staticTexts[label].firstMatch
        for _ in 0..<6 where !row.waitForExistence(timeout: 1.5) { settings.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.exists, "no \(label)\n\(settings.debugDescription)")
        let cell = settings.cells.containing(.staticText, identifier: label).firstMatch
        (cell.exists ? cell : row).tap(); sleep(1)
    }
    func turnOn(_ s: XCUIElement) {
        XCTAssertTrue(s.waitForExistence(timeout: 8), settings.debugDescription)
        if (s.value as? String) != "1" { let i = s.switches.firstMatch; (i.exists ? i : s).tap(); sleep(1) }
    }

    /// Only an app that was just installed shows these steps.
    func test1Setup() throws {
        app.launch(); sleep(1); shot("app-first")
        let allow = app.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 3) {
            allow.tap()
            let ok = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"].firstMatch
            if ok.waitForExistence(timeout: 5) { shot("mic"); ok.tap() }
        }
        let open = app.buttons["Open Settings"].firstMatch
        if !open.waitForExistence(timeout: 5) { throw XCTSkip("The keyboard is already set up") }
        open.tap()
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 30)); sleep(2); shot("settings-1")
        if settings.staticTexts["Keyboards"].firstMatch.waitForExistence(timeout: 5) { tapRow("Keyboards"); shot("settings-2") }
        else {
            for r in ["General", "Keyboard", "Keyboards"] { tapRow(r) }
            settings.descendants(matching: .any)["AddNewKeyboard"].firstMatch.tap(); sleep(1); tapRow("Whisper Ultra"); sleep(1); tapRow("Whisper Ultra")
        }
        let own = settings.switches["Whisper Ultra"].firstMatch
        if own.waitForExistence(timeout: 3) { turnOn(own) }
        turnOn(settings.switches["Allow Full Access"].firstMatch)
        let ok = settings.alerts.buttons["Allow"].firstMatch
        if ok.waitForExistence(timeout: 4) { ok.tap(); sleep(1) }
        shot("settings-3")
    }

    var field: XCUIElement { app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch }
    func openField() {
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 40) && field.waitForExistence(timeout: 40)); field.tap(); sleep(2)
        if !globe.waitForExistence(timeout: 20) { field.tap() }       // a busy computer: the first touch came too early
        for _ in 0..<3 { let c = app.buttons["Continue"].firstMatch; if c.exists { c.tap(); sleep(1) } }
    }
    var backKey: XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Back to the keyboard'")).firstMatch }
    func tapGlobe() {
        if backKey.exists { backKey.tap(); sleep(1) }
        XCTAssertTrue(globe.waitForExistence(timeout: 20), app.debugDescription); globe.tap()
        // Right after an install on a busy computer iOS gives up starting the keyboard and leaves its own there.
        if !panel.waitForExistence(timeout: 15), globe.exists { print("TEXT globe: tapped again"); globe.tap() }
    }
    var globe: XCUIElement { app.buttons["Next keyboard"].firstMatch }
    var appleKeys: XCUIElement { app.keys["a"].firstMatch.exists ? app.keys["a"].firstMatch : app.keys["A"].firstMatch }

    func test2Dictate() {
        openField(); shot("apple"); 
        for round in 1...2 {
            tapGlobe(); XCTAssertTrue(panel.waitForExistence(timeout: 20)); sleep(1); shot("listening-\(round)a"); sleep(4); shot("listening-\(round)b")
            panel.tap()
            shot("writing-\(round)")
            XCTAssertTrue(app.keys["space"].firstMatch.waitForExistence(timeout: 45), "Apple's keyboard did not come back\n\(app.debugDescription)")
            sleep(1); shot("typed-\(round)")
            print("TEXT \(round):", field.value as? String ?? "nil")
        }
    }
    func test3Globe() {
        openField(); tapGlobe(); sleep(5)
        // The field goes away while the panel listens, then comes back.
        app.swipeDown(velocity: .fast); sleep(3); shot("away"); print("TEXT away:", field.value as? String ?? "nil")
        field.tap(); sleep(3); shot("back-again"); print("TEXT back:", now)
        if now == "ABC" { tapGlobe() }        // it is offered until the first words are there
        let last = lastWords()
        XCTAssertTrue(last.exists); shot("last-words"); last.tap(); sleep(2)
        print("TEXT last:", field.value as? String ?? "nil", now)
    }
    /// It is offered until the first words are there, and the pretend microphone speaks at once: a busy Mac may look too late.
    func lastWords() -> XCUIElement {
        let last = app.buttons["Type my last words"].firstMatch
        for round in 0..<3 {
            if round > 0 { backKey.tap(); sleep(4); tapGlobe() }
            for _ in 0..<10 where !last.exists { usleep(50_000) }
            if last.exists { break }
        }
        return last
    }
    /// Without full stops and commas, and with them again.
    func test12Marks() {
        let choice = app.switches["Full stops and commas"].firstMatch
        func choose(_ on: String) {
            app.activate(); XCTAssertTrue(choice.waitForExistence(timeout: 40)); for _ in 0..<4 where !choice.isHittable { app.swipeUp() }
            if choice.value as? String != on { choice.switches.firstMatch.exists ? choice.switches.firstMatch.tap() : choice.tap() }
            let set = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", on), object: choice)
            XCTAssertEqual(XCTWaiter.wait(for: [set], timeout: 20), .completed); shot("marks-\(on)")
        }
        func dictated() -> String {
            openField(); tapGlobe(); XCTAssertTrue(panel.waitForExistence(timeout: 20), app.debugDescription); sleep(5); panel.tap()
            XCTAssertTrue(app.keys["space"].firstMatch.waitForExistence(timeout: 45)); sleep(1)
            let t = field.value as? String ?? ""; print("TEXT marks:", t); return t
        }
        app.launch(); choose("0")
        let bare = dictated(); XCTAssertFalse(bare.contains(".") || bare.contains(","), bare); XCTAssertGreaterThan(bare.count, 10)
        app.terminate(); app.launch(); choose("1")
        XCTAssertTrue(dictated().contains("."))
    }
    /// Back with the key at the top left while talking: nothing is typed, and the words are offered the next time.
    func test9Back() {
        openField(); tapGlobe(); sleep(5); backKey.tap(); sleep(3); shot("went-back")
        print("TEXT after back:", field.value as? String ?? "nil", now)
        tapGlobe()
        let last = lastWords()
        XCTAssertTrue(last.exists); last.tap(); sleep(2); shot("typed-last")
        print("TEXT last:", field.value as? String ?? "nil", now)
    }
    var panel: XCUIElement { app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Tap when you'")).firstMatch }

    /// The key takes a touch everywhere, also where nothing is written, and as soon as the finger is down.
    /// Only the outermost 7 points of the screen are not part of a keyboard: iOS keeps them.
    func test10Taps() {
        openField(); tapGlobe(); sleep(3)
        let f = backKey.frame, w = app.windows.firstMatch.frame
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        var l = [String]()
        for (x, y) in [(20.0, 60.0), (w.width - 20, 60), (20, 230), (w.width - 20, 230), (w.width / 2, 90), (w.width / 2 + 60, 12), (9, 150), (w.width - 9, 150)] {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: f.minY - 2 + y)).tap()
            let gone = !panel.waitForExistence(timeout: 0.1)
            l.append("\(Int(x)),\(Int(y)) \(gone ? "ok" : "LOST")")
            _ = app.keys["space"].firstMatch.waitForExistence(timeout: 15)
            if now != "ULTRA" { app.buttons["Next keyboard"].firstMatch.tap() }
            let start = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Tap to'")).firstMatch
            if !panel.waitForExistence(timeout: 15), start.exists { start.tap(); sleep(1) }
        }
        print("TEXT taps:", l.joined(separator: " | "))
        XCTAssertFalse(l.contains { $0.hasSuffix("LOST") })
    }

    /// The keyboard may still be sliding in on a busy computer: the key is touched once it is in place.
    func next(_ a: XCUIApplication) {
        let k = a.buttons["Next keyboard"].firstMatch
        for _ in 0..<20 where !(k.exists && k.isHittable) { usleep(500_000) }
        k.tap()
    }

    /// Two text fields on a web page: the text goes to the one the cursor is in when the talking ends.
    func test11Fields() {
        let c = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari"); c.launch(); sleep(2)
        let bar = c.textFields["Address"].firstMatch
        if bar.waitForExistence(timeout: 5) { bar.tap() } else { c.buttons["Address"].firstMatch.tap() }
        sleep(1)
        for _ in 0..<3 { let k = c.buttons["Continue"].firstMatch; if k.exists { k.tap(); sleep(1) } }
        c.typeText("data:text/html,<meta name=viewport content=width=device-width><p><input aria-label=one><p><textarea aria-label=two rows=4></textarea>\n"); sleep(2)
        let first = c.webViews.textFields["one"].firstMatch, last = c.webViews.textViews["two"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5), c.debugDescription); first.tap(); sleep(2); shot("web")
        next(c); sleep(4)
        let stop = c.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Tap when you'")).firstMatch
        XCTAssertTrue(stop.exists, c.debugDescription); last.tap(); sleep(2); shot("field-changed")
        if !stop.exists { next(c); sleep(4) }
        stop.tap()
        sleep(6); shot("fields")
        print("TEXT fields:", first.value as? String ?? "nil", "|", last.value as? String ?? "nil")
        XCTAssertTrue((last.value as? String ?? "").hasPrefix("Hey")); XCTAssertFalse((first.value as? String ?? "").hasPrefix("Hey"))
        // The field is left while the text is still being worked out: it is offered the next time. Two quick taps type it once.
        first.tap(); sleep(1); next(c); sleep(4); stop.tap()
        let done = c.buttons["Done"].firstMatch.frame      // the address is the small label above that row
        c.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: (done.maxX + 25) / 2, dy: done.minY - 32)).tap(); sleep(6); shot("other-field")
        // The text was quicker than the tap that leaves the field: it is typed where it belongs, and there is nothing to offer.
        if let t = first.value as? String, t.hasPrefix("Hey") { print("TEXT quicker:", t); XCTAssertEqual(t.components(separatedBy: "Hey").count, 2); return }
        first.tap(); sleep(1); next(c)
        let offer = c.buttons["Type my last words"].firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 5), c.debugDescription); offer.doubleTap(); sleep(2); shot("offered")
        let typed = first.value as? String ?? "nil"; print("TEXT offered:", typed)
        XCTAssertEqual(typed.components(separatedBy: "Hey").count, 2)
    }

    /// Which keyboard is on the screen.
    var now: String {
        if backKey.exists { return "ULTRA" }
        if app.keys["space"].firstMatch.exists { return "ABC" }
        return app.buttons["letters"].firstMatch.exists ? "EMOJI" : "?"
    }
    /// Goes round with the globe and with the panel's own way back, for the order of the keyboards that is set now.
    func test4Order() {
        openField(); var l = [now]
        for _ in 0..<6 {
            let k = switch l.last! { case "ULTRA": backKey; case "ABC": app.buttons["Next keyboard"].firstMatch; default: app.buttons["letters"].firstMatch }
            guard k.waitForExistence(timeout: 3) else { l.append("no key"); shot("nokey"); break }
            k.tap(); sleep(2); l.append(now)
        }
        print("TEXT order:", l.joined(separator: " > "))
    }

    /// The same just after an emoji was picked.
    func test5AfterEmoji() {
        openField(); if now == "ULTRA" { backKey.tap(); sleep(1) }
        var l = [now]
        if now == "EMOJI" { app.buttons["letters"].firstMatch.tap(); sleep(1); l.append(now) }
        let e = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'emoji'")).firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: 3), app.debugDescription)
        e.tap(); sleep(2); l.append(now)
        app.buttons["letters"].firstMatch.tap(); sleep(2); l.append(now)
        app.buttons["Next keyboard"].firstMatch.tap(); sleep(2); l.append(now); shot("after-emoji")
        if now == "ULTRA" { backKey.tap(); sleep(2); l.append(now) }
        print("TEXT after emoji:", l.joined(separator: " > "))
    }

    /// Left open, the app closed, and opened again: where does the way back lead?
    func test6Cold() {
        openField(); var l = [now]
        if now == "EMOJI" { print("TEXT stuck in emoji"); return }
        if now == "ABC" { app.buttons["Next keyboard"].firstMatch.tap(); sleep(2); l.append(now) }
        app.terminate(); openField(); l.append("again " + now)
        if now == "ULTRA" { backKey.tap(); sleep(2); l.append(now) }
        print("TEXT cold:", l.joined(separator: " > "))
    }

    /// The text field goes away while the panel listens, again and again: Apple's keyboard has to be the one that comes back.
    func test7PutAway() {
        openField(); var l = [now]
        for _ in 0..<3 {
            if now == "ABC" { app.buttons["Next keyboard"].firstMatch.tap(); sleep(2); l.append(now) }
            app.swipeDown(velocity: .fast); sleep(2); l.append(now); field.tap(); sleep(2); l.append("back " + now)
        }
        app.buttons["Next keyboard"].firstMatch.tap(); sleep(2); l.append(now)
        XCUIDevice.shared.press(.home); sleep(2); app.activate(); sleep(2); if now == "?" { field.tap(); sleep(2) }
        l.append("home " + now)
        print("TEXT away:", l.joined(separator: " > "))
    }

    /// The same with other waits in between: how often does the panel come up by itself?
    func test8Waits() {
        openField(); var l = [String]()
        for wait in [0.3, 5, 1, 4, 2, 3] {
            if now == "ABC" { app.buttons["Next keyboard"].firstMatch.tap() }
            _ = backKey.waitForExistence(timeout: 3); usleep(UInt32(wait * 1_000_000))
            app.swipeDown(velocity: .fast); sleep(2); let away = now; field.tap(); sleep(2)
            l.append("\(wait) s: \(away) \(now)")
            if now == "ULTRA" { shot("itself-\(wait)"); backKey.tap(); sleep(1) }
        }
        print("TEXT waits:", l.joined(separator: ", "))
    }
}
