import Foundation
import WhisperUltraKit

/// Spoken lists become lists, and sentences that merely look like one stay sentences.
func listChecks() -> Int {
    let p = Polish(settings: Settings())
    var bad = 0
    func written(_ s: String) -> String { let w = p.run(words(s), last: true); return p.list(w) ?? Polish.text(w) }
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
        // Said in other ways: a heading, a marker without a pause, something taken off again.
        ("Shopping list: rice, beans, two onions, and a jar of pickles. That's all.", "Shopping list:\n- Rice\n- Beans\n- Two onions\n- A jar of pickles\n\nThat's all."),
        ("Shopping list. Rice. Beans. Onions. Pickles. See you tonight.", "Shopping list:\n- Rice\n- Beans\n- Onions\n- Pickles\n\nSee you tonight."),
        ("Buy: lemons, sparkling water, napkins, and candles.", "Buy:\n- Lemons\n- Sparkling water\n- Napkins\n- Candles"),
        ("Tasks. Call the plumber. Order new lamps. Clean the oven. Reply to Nora.", "Tasks:\n- Call the plumber\n- Order new lamps\n- Clean the oven\n- Reply to Nora"),
        ("Action items. Nora to call the venue. Omar to print the badges. Me to book the band.", "Action items:\n- Nora to call the venue\n- Omar to print the badges\n- Me to book the band"),
        ("Agenda for Tuesday. Budget. Hiring. Office move.", "Agenda for Tuesday:\n- Budget\n- Hiring\n- Office move"),
        ("Pros: it's fast, it's cheap, it's simple. Cons: it's new, no support, few users.", "Pros:\n- It's fast\n- It's cheap\n- It's simple\n\nCons:\n- It's new\n- No support\n- Few users"),
        ("First open the window, second water the plants, third lock the door.", "1. Open the window\n2. Water the plants\n3. Lock the door"),
        ("Firstly the room is too small, secondly the chairs are broken, and lastly the light is bad.", "1. The room is too small\n2. The chairs are broken\n3. The light is bad"),
        ("First of all, check the oil. Second of all, fill the tank.", "1. Check the oil\n2. Fill the tank"),
        ("First thing, check the oil. Second thing, fill the tank. Third thing, clean the glass.", "1. Check the oil\n2. Fill the tank\n3. Clean the glass"),
        ("First we check the oil. Second we fill the tank.", "1. We check the oil\n2. We fill the tank"),
        ("First, boil the water. Then add the pasta. Then stir it. Finally, drain it.", "1. Boil the water\n2. Add the pasta\n3. Stir it\n4. Drain it"),
        ("Bullet call the plumber, bullet order lamps, bullet clean the oven.", "- Call the plumber\n- Order lamps\n- Clean the oven"),
        ("Dash call the plumber. Dash order lamps. Dash clean the oven.", "- Call the plumber\n- Order lamps\n- Clean the oven"),
        ("There are three options. Option one, rent a van. Option two, hire a driver. Option three, take the train.", "There are three options:\n1. Rent a van\n2. Hire a driver\n3. Take the train"),
        ("Add these to the backlog: dark mode, faster search, and a login by email.", "Add these to the backlog:\n- Dark mode\n- Faster search\n- A login by email"),
        ("Can you fix these: the menu flickers, the logo is blurry, and the footer is missing.", "Can you fix these:\n- The menu flickers\n- The logo is blurry\n- The footer is missing"),
        ("Here's the list. Paint. Brushes. Tape. Thanks.", "Here's the list:\n- Paint\n- Brushes\n- Tape\n\nThanks."),
        ("Priorities: first safety, second speed, third price.", "Priorities:\n1. Safety\n2. Speed\n3. Price"),
        ("Grocery list, I need rice, I need beans, and I need salt.", "Grocery list:\n- Rice\n- Beans\n- Salt"),
        ("For the cake you need 200 grams flour, 3 eggs, 1 cup milk, and a pinch of salt.", "For the cake you need:\n- 200 grams flour\n- 3 eggs\n- 1 cup milk\n- A pinch of salt"),
        ("Grocery list: rice, beans, salt, honey. Actually scratch the beans.", "Grocery list:\n- Rice\n- Salt\n- Honey"),
        ("Grocery list: rice, beans, salt, honey. Remove the honey. Thanks a lot.", "Grocery list:\n- Rice\n- Beans\n- Salt\n\nThanks a lot."),
        ("One, call the plumber. Two, order lamps. Actually scratch two. Three, clean the oven.", "1. Call the plumber\n2. Clean the oven"),
        ("Remind me to call the plumber, order new lamps, and clean the oven. Scratch the lamps.", "Remind me to:\n- Call the plumber\n- Clean the oven"),
    ]
    for (say, want) in lists.share { let got = written(say); if got != want { bad += 1; print("WRONG  list: \(say)\n---\n\(got)\n--- wanted\n\(want)\n---") } }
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
        // Things and doings named in a sentence, stories in order, statements with examples.
        "We need patience, luck, and a bit of help.", "I need tea, honey, and a warm blanket.",
        "Tomorrow we'll clean the house, cook dinner, and watch the game.", "I want to see the sea, eat good food, and read a book.",
        "First Nora sang, then Omar danced, then everybody clapped.", "First, I missed the bus. Second, I lost my wallet. Third, I forgot my speech.",
        "First call was short, second call was long, third call was a mess.", "Everything I like is there, the river, the trees, and the old bridge.",
        "Everything we packed is wet, the tent, the bags, and the food.", "Go to the menu, the settings, and turn off the sound.",
        "Please bring Nora, her brother, and the dog.", "You should relax, breathe, and stop worrying.",
        "The plan is to open a shop, hire a cook, and sell bread.", "Bullet trains are fast, bullet journals are fun, and bullet points are boring.",
        "Dash called. Dash wants pizza.", "Option one costs more, option two takes longer, and option three is risky.",
        "Tasks like this take time. Be patient. Ask for help.", "Bugs. I hate bugs. They are everywhere.",
        "Here's the list. I made it last night. Let me know what you think.", "Read this: it's short, it's sharp, and it's true.",
        "It takes 2 hours by car, 3 hours by bus, and 5 hours by bike.", "Number one, I miss you. Number two, please come home.",
        "I like dogs, cats, birds, not snakes.", "We had milk, eggs, bread. Forget the eggs, they were bad.",
        "We should call Nora, ask her about the keys, and then decide.",
    ]
    let whole: Set = ["We had milk, eggs, bread. Forget the eggs, they were bad.", "I like dogs, cats, birds, not snakes."]        // not a word may go
    for s in sentences.share { let got = written(s); if got.contains("\n") || whole.contains(s) && got != s { bad += 1; print("WRONG  not a list: \(s)\n---\n\(got)\n---") } }
    var off = Settings(); off.lists = false
    if Polish(settings: off).list(words("Grocery list: milk, eggs, bread.")) != nil { bad += 1; print("WRONG  lists are off") }
    var german = Settings(); german.language = "de"
    if Polish(settings: german).list(words("One, milk. Two, eggs. Three, bread.")) != nil { bad += 1; print("WRONG  lists are for English") }
    // At the cursor: a list begins on its own line, and no space hangs behind it.
    for (before, text, want) in [("Hello", "- Milk\n- Eggs", "\n- Milk\n- Eggs"), ("", "- Milk\n- Eggs", "- Milk\n- Eggs"), ("Hello.\n", "1. Milk\n2. Eggs", "1. Milk\n2. Eggs"), ("Hello.", "Grocery list:\n- Milk\n- Eggs", " Grocery list:\n- Milk\n- Eggs"),
                                 ("Buy:\n- Milk\n- Eggs", "I will be there at six.", "\n\nI will be there at six. "), ("Buy:\n- Milk\n- Eggs", "and bread", " and bread "), ("Buy:\n- Milk\n- ", "The bread from the corner.", "The bread from the corner. ")] {
        let got = ContextPolish.formatForCursor(text, before: before, after: "", trailingSpace: true)
        if got != want { bad += 1; print("WRONG  list at the cursor: \(got.debugDescription), wanted \(want.debugDescription)") }
    }
    // A name put right inside a list is learned, and the list stays one.
    let e = Learning.edit("Grocery list:\n- Milk\n- Chobanee\n- Eggs", "Grocery list:\n- Milk\n- Chobani\n- Eggs")
    if e.meant != "Grocery list:\n- Milk\n- Chobani\n- Eggs" { bad += 1; print("WRONG  edit in a list: \(e)") }
    return bad
}
