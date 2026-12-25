import Foundation
import WhisperUltraKit

/// Spoken lists become lists, and sentences that merely look like one stay sentences.
func listChecks() -> Int {
    let p = Polish(settings: Settings())
    var bad = 0
    func written(_ s: String) -> String { let w = p.run(words(s)); return p.list(w) ?? Polish.text(w) }
    let lists: [(String, String)] = [
        ("Grocery list, milk, eggs, bread, and butter.", "Grocery list:\n- Milk\n- Eggs\n- Bread\n- Butter"),
        ("Grocery list: milk, eggs, bread and butter.", "Grocery list:\n- Milk\n- Eggs\n- Bread\n- Butter"),
        ("Grocery list. Milk, eggs, bread.", "Grocery list:\n- Milk\n- Eggs\n- Bread"),
        ("Grocery list. Milk. Eggs. Bread.", "Grocery list:\n- Milk\n- Eggs\n- Bread"),
        ("Okay, grocery list, chicken breast, two avocados, mac and cheese.", "Okay, grocery list:\n- Chicken breast\n- Two avocados\n- Mac and cheese"),
        ("So for my grocery list I need milk, eggs, bread and butter.", "So for my grocery list I need:\n- Milk\n- Eggs\n- Bread\n- Butter"),
        ("Shopping list for tomorrow: oat milk, iPhone charger, and tape. Thanks.", "Shopping list for tomorrow:\n- Oat milk\n- iPhone charger\n- Tape\n\nThanks."),
        ("Hey, see you later. To-do list, call Bob, send the invoice, book flights. Anyway, talk soon.", "Hey, see you later.\n\nTo-do list:\n- Call Bob\n- Send the invoice\n- Book flights\n\nAnyway, talk soon."),
        ("My to do list for today is this. One, call Bob. Two, send the invoice.", "My to do list for today is this:\n1. Call Bob\n2. Send the invoice"),
        ("Here's the guest list: Anna, Bob, Carl.", "Here's the guest list:\n- Anna\n- Bob\n- Carl"),
        ("Bullet points: fast, private, free.", "- Fast\n- Private\n- Free"), ("Numbered list, wake up, stretch, run.", "1. Wake up\n2. Stretch\n3. Run"),
        ("I need three things. One, milk. Two, eggs. Three, bread.", "I need three things:\n1. Milk\n2. Eggs\n3. Bread"),
        ("One, fix the login. Two, ship it on Friday.", "1. Fix the login\n2. Ship it on Friday"),
        ("We need to do this. First, open the app. Second, click on settings. Third, turn it off. That should fix it.", "We need to do this:\n1. Open the app\n2. Click on settings\n3. Turn it off\n\nThat should fix it."),
        ("First, wash the rice, second, boil the water, and finally, wait ten minutes.", "1. Wash the rice\n2. Boil the water\n3. Wait 10 minutes"),
        ("Two reasons. First, it is slow. Second, it costs too much.", "Two reasons:\n1. It is slow\n2. It costs too much"),
        ("Number one, speed. Number two, accuracy. Number three, privacy.", "1. Speed\n2. Accuracy\n3. Privacy"),
        ("Step one, open the door. Step two, walk in.", "1. Open the door\n2. Walk in"),
        ("Bullet point milk bullet point eggs bullet point bread.", "- Milk\n- Eggs\n- Bread"),
        ("Notes from today, bullet point, the launch moved to May. Next bullet point, Anna writes the post.", "Notes from today:\n- The launch moved to May\n- Anna writes the post"),
        ("1. Call Bob. 2. Send the invoice. 3. Sleep.", "1. Call Bob\n2. Send the invoice\n3. Sleep"),
        ("Grocery list, milk, eggs, bread. To-do list, call Bob, book flights, clean up.", "Grocery list:\n- Milk\n- Eggs\n- Bread\n\nTo-do list:\n- Call Bob\n- Book flights\n- Clean up"),
        // As the speech model really writes them.
        ("Grocery list Milk, eggs, bread, and butter.", "Grocery list:\n- Milk\n- Eggs\n- Bread\n- Butter"),
        ("Grocery list milk, eggs, bread, and butter.", "Grocery list:\n- Milk\n- Eggs\n- Bread\n- Butter"),
        ("Packing list for the trip sunscreen, charger, passport, shoes.", "Packing list for the trip:\n- Sunscreen\n- Charger\n- Passport\n- Shoes"),
        ("Packing list for Lisbon sunscreen, charger, passport.", "Packing list for Lisbon:\n- Sunscreen\n- Charger\n- Passport"),
        ("Packing list for Lisbon, sunscreen, charger, passport.", "Packing list for Lisbon:\n- Sunscreen\n- Charger\n- Passport"),
        ("Shopping list Apples, Bananas, Oranges, Yogurt.", "Shopping list:\n- Apples\n- Bananas\n- Oranges\n- Yogurt"),
        ("Okay, so for my grocery list, I need milk, eggs, two avocados, and rice.", "Okay, so for my grocery list, I need:\n- Milk\n- Eggs\n- Two avocados\n- Rice"),
        ("To do list for today. Call the bank, send the invoice, and book the flights.", "To do list for today:\n- Call the bank\n- Send the invoice\n- Book the flights"),
        ("I need three things one, fix the login page, two, call Bob, three, ship it on Friday.", "I need three things:\n1. Fix the login page\n2. Call Bob\n3. Ship it on Friday"),
        ("First, I need to finish the slides. Second, I need to call the bank. And third, I need to book flights.", "1. I need to finish the slides\n2. I need to call the bank\n3. I need to book flights"),
        ("First, I need to finish the slides. Second, I need to call the bank. And third, I need to book flights. That is all for today.", "1. I need to finish the slides\n2. I need to call the bank\n3. I need to book flights\n\nThat is all for today."),
        ("Step one. Open the app. It takes a second. Step two. Press the key.", "1. Open the app. It takes a second.\n2. Press the key."),
        ("Bullet point. The launch moved to May. Bullet point. Anna writes the post.", "- The launch moved to May\n- Anna writes the post"),
        ("Number one speed, number two accuracy, number three privacy.", "1. Speed\n2. Accuracy\n3. Privacy"),
        ("Can you make a list? One apple, two bananas, three oranges.", "Can you make a list?\n- One apple\n- Two bananas\n- Three oranges"),
        ("One, is it fast? Two, is it private? Three, is it free?", "1. Is it fast?\n2. Is it private?\n3. Is it free?"),
    ]
    for (say, want) in lists { let got = written(say); if got != want { bad += 1; print("WRONG  list: \(say)\n---\n\(got)\n--- wanted\n\(want)\n---") } }
    let sentences = [
        "I bought milk, eggs, bread, and butter.", "I made a grocery list, went to the store, and came home.", "I made a list, went to the store, bought milk, and came home.",
        "The grocery list is long, boring, and useless.", "Check the mailing list, the docs, the wiki, and the repo.", "This list, that list, and the other list are wrong.",
        "Make a list of fruits, vegetables, meats, and fish.", "On the list, Bob, Alice, and Carl are missing.", "Put it on the list, please, thanks, and goodbye.",
        "One of them is late, two of them are early, and three are here.", "I have one dog, two cats, and three birds.", "One, two, three, four.", "Three, two, one, go.",
        "My number one priority is speed and my number two priority is cost.", "Step one is to open the app and step two is to click.", "First, thanks for coming. Second, sorry for the wait.",
        "At first I was happy, then second thoughts came, and third I left.", "She came first, he came second, and I came third.", "First place goes to Anna, second place goes to Bob, third place goes to Carl.",
        "This bullet point is wrong and that bullet point is right.", "He dodged a bullet, then another bullet, and ran.", "Is this the grocery list? Milk, eggs, and bread?",
        "Can you send me the to-do list, please?", "The to-do list, which I wrote yesterday, is on the table, next to the lamp.", "On the first, we fly. On the second, we rest. On the third, we work.",
        "We met at one, two people left, and three stayed.", "Page one, page two, and page three are missing.", "Item one in the cart is broken and item two is late.",
        "I crossed it off my bucket list, finally, after years, and it felt great.", "The agenda is full.", "I need my checklist. Where did you put it?",
        "Shopping list apps, notes, and calendars all do the same.", "The packing list for the summer trip sunscreen, charger, and shoes.", "The to-do list feature, the calendar, and the notes work.",
        "Is it on the list? Bob, Anna, and Carl asked.", "I looked at the shopping list yesterday, called Bob, and left.",
        "He was number one, then number two, then nobody.", "It was one, maybe two, maybe three days.",
    ]
    for s in sentences { let got = written(s); if got != Polish.text(p.run(words(s))) { bad += 1; print("WRONG  not a list: \(s)\n---\n\(got)\n---") } }
    var off = Settings(); off.lists = false
    if Polish(settings: off).list(words("Grocery list: milk, eggs, bread.")) != nil { bad += 1; print("WRONG  lists are off") }
    var german = Settings(); german.language = "de"
    if Polish(settings: german).list(words("One, milk. Two, eggs. Three, bread.")) != nil { bad += 1; print("WRONG  lists are for English") }
    // At the cursor: a list begins on its own line, and no space hangs behind it.
    for (before, text, want) in [("Hello", "- Milk\n- Eggs", "\n- Milk\n- Eggs"), ("", "- Milk\n- Eggs", "- Milk\n- Eggs"), ("Hello.\n", "1. Milk\n2. Eggs", "1. Milk\n2. Eggs"), ("Hello.", "Grocery list:\n- Milk\n- Eggs", " Grocery list:\n- Milk\n- Eggs")] {
        let got = ContextPolish.formatForCursor(text, before: before, after: "", trailingSpace: true)
        if got != want { bad += 1; print("WRONG  list at the cursor: \(got.debugDescription), wanted \(want.debugDescription)") }
    }
    // A name put right inside a list is learned, and the list stays one.
    let e = Learning.edit("Grocery list:\n- Milk\n- Chobanee\n- Eggs", "Grocery list:\n- Milk\n- Chobani\n- Eggs")
    if e.meant != "Grocery list:\n- Milk\n- Chobani\n- Eggs" { bad += 1; print("WRONG  edit in a list: \(e)") }
    return bad
}
