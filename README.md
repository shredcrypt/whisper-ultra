# Whisper Ultra

Hey y'all! Whisper Ultra turns your voice into text on your Mac faster than anything else I've used, and it understands you even when you whisper in a loud café. Hold right ⌥, talk, let go: your words are typed where the cursor is, about a fifth of a second later.

[繁體中文說明](#繁體中文)

Everything happens on your Mac. No account, no cloud, no subscription, and your voice never leaves the computer.

![Live preview while speaking](docs/preview.png)

## What it does

- **Hold to talk, or tap to start and tap again to finish.** Escape cancels. The key works again the moment you let go, so you can carry on while the last text is still landing.
- **Live preview.** You see your words while you speak. Lighter words are still settling, and a dotted orange line marks a word it isn't sure about.
- **Whispers.** In a quiet room or a noisy café. The Mac's own microphone is turned all the way up while you talk and put back afterwards.
- **You can talk right away.** For 2 minutes after a dictation it also has the 0.4 seconds before you pressed the key, so nothing at the start is lost. After a longer break, start talking when the bars light up: usually within 0.1 seconds, now and then 0.3 (the microphone is off in between, so it doesn't listen all day). You can keep it ready longer, or always, in Settings.
- **Your last word stays whole.** After you let go it listens on until you're really done, so a final "t" or "k" is still there.
- **Lists write themselves.** Say "grocery list, milk, eggs and bread" and you get bullets. Say "one, call the bank, two, send the invoice" and you get a numbered list. Without any such words too: "today I need to finish the slides, call my mom, and go to the gym" is typed as a list, "she was tired, hungry, and cold" stays a sentence. "New line" and "new paragraph" do what they say.
- **Only your voice.** It gets to know how you sound and leaves out what other people say, so the table next to you doesn't end up in your text. Where music is playing it goes further: it pulls your voice out of the song, so the lyrics stay out too. It keeps getting better with dictations where yours is the only voice. Want a friend to try it? Turn off "Only my voice" in the menu bar or in Settings.
- **It learns from your edits.** Fix a misheard name right where you dictated it, it gets it right the next time, and a small pop-up tells you what it learned. The moment your cursor leaves the word, it looks. It can tell a mishearing from you changing your mind: "Pemans" → "Pamance" counts, "Monday" → "Tuesday" doesn't (and it tells you that nothing was learned).
- **It gets better the more you talk.** It notices the names and unusual words you keep saying and listens for them from then on. Nothing to set up, nothing to correct: your own Mac does it in a moment, from your own dictations, and nothing is sent anywhere. Settings shows which words it knows, and one click makes it forget one.
- **History with a box under every text.** Type what you really meant, press Return, and it tells you what it learned. You can undo it.
- **Your names, spelled right.** It listens for the names in your dictionary in the sound itself. Misspellings you add, or that it learned from your fixes, are also changed in the finished text.
- **Say it wrong, fix it out loud.** "Meet at 3, wait no, 4" becomes "Meet at 4". "Scratch that" takes back the last sentence. What you took back stays in the history.
- **Repeats and false starts are gone.** "I think we should, I think we should wait" becomes "I think we should wait". It can only leave words out, never write new ones, so nothing you didn't say ends up in the text (English for now).
- **Voice snippets.** Say "insert my email" and it types your address, also in the middle of a sentence (so pick a phrase you never say otherwise).
- **Spacing and capitals that fit** the sentence you're in, numbers and codes as digits, no "um" and "uh", no "I I think" or a sentence you started twice.
- **Full stops and commas, or not.** Nobody ends a chat message with a full stop. In Settings you can have them left out in chat apps (Signal, WhatsApp, Telegram, Messages, Discord, LINE, WeChat, Viber) or everywhere: "Running late sorry See you at 6:30". Question marks stay, and so do 3.5, 1,000 and example.com.
- **English or Traditional Chinese (繁體中文).** The whole app, every button and message, in either one. It follows your Mac, or you choose in Settings. And it types what you say in Traditional characters, the way they are written in Taiwan, with Chinese punctuation. 12 more languages work for dictation too.
- **Speak more than one language?** Tick them in Settings ("Languages you switch between") and just talk: it hears which one it is and never takes you for a third. One language per sentence works best (when you change in the middle of one, a few words can get lost).
- **Moving over?** It picks up your dictionary and snippets from Wispr Flow, Handy and T3 Code (it only reads them and changes nothing there). There's room for 100 words and 100 snippets; if some of yours don't fit, it tells you.

![History with a correction box under every text](docs/history.png)

## Install

You need a Mac with Apple Silicon (M1 or newer) and macOS 26 or newer. Nothing else.

1. Open **Terminal** (press ⌘ and Space, type `Terminal`, press Return).
2. Copy this line, paste it there and press Return:

```
curl -fsSL https://raw.githubusercontent.com/shredcrypt/whisper-ultra/main/scripts/get.sh | zsh
```

3. The app opens by itself. At the top of its window it shows two things to allow: the **microphone**, so it can hear you, and the **keyboard** (macOS calls this Accessibility), so the key works in every app and the text lands where you type.
4. It gets its speech model, about 450 MB, once. The bar in the window shows how far it is, and it's usually a few minutes. Then click into any text box, hold right ⌥, talk, let go.

It sits in the menu bar and opens at login (you can switch that off in Settings). Along the way it gets two more small models: one that tells voices apart (13 MB) and one that pulls yours out of music (57 MB).

**Updates come by themselves** (from version 1.3 on). It looks for a new version every few hours, and puts it in place while you're away from the Mac: three minutes without a key or the mouse, its window closed and nothing being dictated. Your words, settings and permissions stay. Don't want to wait? Open its window: the line at the top is green when you have the latest version, and when it's red, click **Update**, then **Reopen**. You can switch this off in Settings → Advanced → Update by itself.

**Still on 1.2 or older?** Click **Update**, then **Reopen** once (that version can't do it by itself yet). After that you never have to again.

The line above gets a ready-made app from this page and checks that it was signed with this project's own key before it puts it in Applications. Use the line and not a download in the browser: macOS blocks those, because the app isn't registered with Apple (that takes a paid yearly membership).

### Build it yourself

You need Apple's free command line tools (`xcode-select --install`). The full Xcode works too.

```
git clone https://github.com/shredcrypt/whisper-ultra.git
cd whisper-ultra
scripts/install.sh
open "/Applications/Whisper Ultra.app"
```

To update your own build: `git pull`, run `scripts/install.sh` again, then quit and reopen the app. Without an Apple signing certificate you allow both things again after an update (macOS then sees every build as a new app). Use the "Open Settings" button in the app for that: it clears the old entry first, which otherwise looks switched on but does nothing. If you have Xcode, a free certificate from Xcode → Settings → Accounts saves you this step.

### Remove it

Quit it and delete the app, `~/Library/Application Support/Whisper Ultra` (your words and recordings) and, in `~/Library/Application Support/FluidAudio/Models`, the folders `cohere-transcribe-2.0-nano`, `whisper-ultra-voice` and `whisper-ultra-isolate` (the models). If you tried the Parakeet models too, their folders are in the same place. The log is in `~/Library/Logs/Whisper Ultra`.

## Your data

- Your words, settings and recordings live in `~/Library/Application Support/Whisper Ultra`, readable only by your user account. The only things the app downloads are the speech model and the two small voice models, plus new versions of itself. Every few hours, and when you open its window, it reads the newest version number from this page. Nothing about you is sent along. With "Update by itself" off, it only looks when you open the window.
- **Recordings are on by default** (so you can play a dictation back, and so your corrections have the real sound next to them). They take about 1 MB a minute and stop at 5 GB. Change the limit, turn them off or delete them all in Settings. The oldest go first; ones you corrected stay.
- A dictation of more than 20 seconds, or any one while the speech model isn't ready, gets a temporary copy of its sound in the same folder while you speak (also with recordings off, but not in Raw audio mode), so a crash, an empty battery or a shutdown in the middle doesn't eat it. It's deleted as soon as the text is in the history. If the app never got that far, the text shows up in the history at the next start.
- What it knows about your voice is in two files in that folder: `voice-profile.json` (a list of numbers) and `voice-keys.json` (up to six 3-second samples of you, the clearest ones so far, which it needs to find you in loud music). They never leave your Mac. "Learn my voice again" in Settings clears both. While "Only my voice" is off, nothing is learned from voices or edits (so a friend trying the app doesn't leave their voice or their names behind).
- The names and words you use often are found on your Mac, in your own saved recordings' text. The list isn't even saved: it's made again each time the app starts. Turn off "Learn the words you use" and it stops. Words you told it to forget stay forgotten.
- To learn from an edit it looks only at the text box it typed into, for about four minutes, and keeps nothing but the sentence you dictated. It never notes which letters you type. From the keyboard it only picks out Return, Escape and your dictation key.
- Names on your screen help it spell. That can be switched off too, and none of it is saved.
- The log (`~/Library/Logs/Whisper Ultra/whisper-ultra.log`) has times and errors, never your words.

## How fast and how accurate

Measured on a MacBook Air M4 with 16 GB. The recordings are my own test mix of public audiobook clips, whispers and café noise.

| Speed and memory | |
|---|---|
| Letting go → text ready, 27 dictations of 3 to 44 seconds played in real time, "Only my voice" on | median **178 ms**, slowest 368 ms (the first one after starting the app) |
| The same after talking for over a minute | 124–251 ms |
| The same with loud music on top, 63 dictations | median 292 ms, slowest 636 ms |
| Since 1.5.3, in loud places, when it isn't sure and reads the sentence again (14 hard dictations, other apps running) | median about 0.6 s instead of 0.3 s, slowest 1.2 s |
| First words on screen after pressing the key | about 0.5 s |
| Memory while loaded and dictating, also after talking for over a minute, with "Only my voice" on | 62–119 MB (about 160 MB for a moment right after loading) |
| In a loud place, while the third voice model is working | 260 to 300 MB, up to about 400 MB when it reads a sentence again (given back after three dictations in a quiet place) |
| For comparison, from their own logs on the same Mac (median) | Wispr Flow 929 ms, Handy 1340 ms |

Pasting comes on top: 10 to 50 ms, depending on the app.

| Word errors (lower is better) | |
|---|---|
| Normal voice, quiet | 3.6% |
| Whisper, quiet / very faint | 2.7% / 2.5% |
| Whisper, café noise 10 dB / 5 dB below the whisper / equally loud | 5.2% / 6.1% / 13.2% |
| Normal voice, café noise 5 dB below the voice / equally loud | 7.7% / 17.5% |
| Talks of over a minute | 4.3% |
| Sentences with names, without → with the names in the dictionary | 5.9% → 1.7% |

| Learning your words by itself: public recordings of people reading aloud, about 1,500 sentences each. The names it had picked up came out right | before | after |
|---|---|---|
| In café noise | 141 of 163 | **151 of 163** |
| In a quiet room | 189 of 197 | **196 of 197** |

That's what it's for: your names. All other words stay as good as they were (word errors 5.34% → 5.31% in the café, 2.00% → 1.98% in the quiet room), and with 60 words picked up it's as fast as with none.

| "Only my voice" with loud music: my dictations mixed with recordings from a real café, songs and all | with | without |
|---|---|---|
| Nobody dictating, only the café and its songs, 30 recordings: something was typed | **0** | 25 |
| Music a little louder than me (2 dB), 34 dictations: wrong words / held back as unsure | 11.9% / 1 | 11.6% / 0 |
| Music much louder than me (7 dB), 34 dictations: wrong words / held back as unsure | 19.1% / 4 | 23.8% / 1 |

| Reading unsure sentences again in loud places (since 1.5.3), 142 mixes of 71 quiet dictations of mine with real background noise (the method was worked out on 142 others, only its last detail on both): wrong words | before | after |
|---|---|---|
| Voice 3 dB louder than the noise | 16.3% | **14.5%** |
| Voice 2 dB softer than the noise | 53.0% | **50.1%** |

| "Only my voice", 190 test scenes: my own dictations mixed with public recordings of strangers | |
|---|---|
| Me alone, quiet or in café noise up to equally loud: speech lost | 0% |
| Taking turns with others: my speech lost / theirs left out | 0.7% / 86–89% |
| Only somebody else talks: left out | 94% quiet, 81% in a café |

Good to know:

- "Only my voice" needs about 3 dictations, 20 seconds in all, somewhere quiet, to know you (until then everybody is typed, songs too; in a loud place it could take a singer for you, so it doesn't learn there). If you already have recordings, it learns from those right away.
- When in doubt, it keeps the words (losing yours would be worse than a stray one from the next table). That goes for remarks under a second or so, for whispers it can't place, and for somebody talking at the very same moment as you.
- In loud music it's the other way round: words that it can't clearly tell are yours are shown and kept in the history, but not typed (otherwise you'd get lyrics). If the music is so loud that you can't be heard at all, it says so and tells you what helps: closer to the Mac, a bit louder, or the microphone in your earbuds.
- Did it leave you out? Click "That was me" in the menu or in the history: the whole text comes back and it's copied. If yours is the only voice in the recording, it learns that this is you too (not where it's loud, so it never mistakes a singer for you).
- With "Only my voice" off, 5 of 60 pieces of pure café chatter still typed a short sentence (other people's speech is real speech).
- It learns names, unusual words, your spellings and the sound of your voice. The speech model itself stays the same (I tried training it further on a voice, and it didn't get better from it).
- A word counts as yours after it came out clearly in two dictations. It keeps the 60 you use most.
- It learns from your fixes in English and Chinese (in Chinese a fix counts when the new characters sound the same, and everyday words are only changed in that one sentence, because they are right in others). In other languages, add names to the dictionary. Self-corrections, lists and picking up words by itself are English only (their rules are written for English). Dictation itself works in 14 languages, or 25 European ones with Parakeet v3.

## How it works

1. **Microphone → clean sound.** 16 kHz, rumble below 80 Hz removed, then quiet speech is lifted by up to 60 dB with a soft limit. There's no noise remover on purpose (they delete the soft consonants of a whisper).
2. **Speech model.** Cohere Transcribe 2.0 Nano runs on the Mac's Neural Engine through a trimmed, extended copy of [FluidAudio](https://github.com/FluidInference/FluidAudio). Work starts while you're still talking, so there's little left to do when you let go. It stays in memory, so it's there every time you press the key. If the Neural Engine isn't ready yet (macOS prepares the model for it after an install or a system update), the processor reads the same model until then. macOS needs about 2.5 GB of free disk space for this; with less, the model starts slowly and takes about 2 GB of memory, and the app tells you so.
3. **Names.** Wherever a name from your dictionary, or one you use often, could start, the model tries to spell it and its own probabilities decide if it fits the sound. Only a name that fits from start to end is kept.
4. **Long talks** are cut at pauses, so letting go only reads the last few seconds.
5. **Voices.** Two small models listen along: one hears who speaks when, the other turns each voice into 256 numbers and compares them with yours. What is surely somebody else is silenced before the speech model reads it.
6. **Loud places.** When the room itself is loud, a third model ([VoxLock](https://github.com/arbazsiddiqui/voxlock), which I trained further on songs, whispers and laptop microphones) follows your voice while you talk. The speech model hears the original only while you speak, and next to nothing in between. When it isn't sure of what it read, and you aren't nearly drowned, it reads the sentence once more, this time from four versions of the sound at once (the cleaned one, the recording as it is, a little faster and a little slower), and picks the words that all of them make likely together. Where the filter heard nobody for a while, it stays as quiet in all four, so that hardly anything of other people and songs comes back. In a quiet place it isn't loaded, and after three quiet dictations its memory is free again.
7. **Noise.** Unsure text is held back and stays in the history, and a model that gets stuck repeating itself is stopped.
8. **Writing rules** for numbers, lists, self-corrections, snippets and spacing. Plain code, then a small model of its own (14 MB, a few milliseconds) that marks every word as "stays", "goes" or "on a list". No chatbot rewriting you (an optional tidy-up by Apple's text model on your Mac is off by default, because it adds a second or two).
9. **Paste.** Your clipboard is put back afterwards, and if there was no text box, it tells you.

## Checks

`scripts/check.sh` tests the rules, learning, names, voices, Traditional Chinese (all texts are there, the right characters are typed), pasting and the history window in about two minutes. It needs no microphone and types nowhere (the people in the voice test are the Mac's own computer voices, written to files). Nothing pops up on your screen while it runs. With your own recordings, `WhisperUltraCheck` measures more: `live`, `long`, `names`, `mine`, `volume`, `own`, `own-live`, `loud`.

## 繁體中文

嗨！Whisper Ultra 是我做的 Mac 聽寫 App：按住右邊的 ⌥ 說話，放開後，文字就會打在游標的位置，在吵雜的咖啡廳裡小聲說也聽得懂。所有處理都在你的 Mac 上完成，不用帳號，聲音不會離開你的電腦。

**安裝**（需要 Apple 晶片的 Mac，以及 macOS 26 或以上版本）

1. 打開「終端機」：按 ⌘ 和空白鍵，輸入「終端機」，再按 Return。
2. 拷貝這一行，貼上後按 Return：

```
curl -fsSL https://raw.githubusercontent.com/shredcrypt/whisper-ultra/main/scripts/get.sh | zsh
```

3. App 會自己打開。照視窗最上面的步驟，允許使用麥克風和鍵盤（macOS 稱為「輔助使用」）。
4. 語音模型（約 450 MB）只需要下載一次，通常幾分鐘就好。

**用中文聽寫：** 在設定的「你說的語言」選「中文（繁體）」。如果你的 Mac 本來就用繁體中文，它會自動選好。打出來的是台灣慣用的繁體字和全形標點。

**越用越準：** 聽錯名字時，直接在文字裡改掉（換成同音的字），它就會記住，下次寫對。「反映」和「反應」這類常用詞只改那一句（因為在別的句子裡可能是對的）。你也可以先把名字加進設定裡的詞典；兩個字的名字要再加上常被聽成什麼（因為同音的詞太多）。它也會越來越熟悉你的聲音。這些都只留在你的 Mac 上。

**更新：** 從 1.3 版開始會自動更新：每隔幾小時檢查一次，並在你沒有使用 Mac 時換成新版（可以在設定的「進階」裡關掉「自動更新」）。不想等的話，打開視窗：最上面顯示綠色，就是最新版本；變成紅色時，按「更新」，再按「重新打開」。如果你還在用 1.2 或更舊的版本，請先這樣手動更新一次。

**你的錄音和資料：** 錄音預設會存在你的 Mac 上（方便你重聽，改錯字時也能對照聲音），每分鐘約 1 MB，最多 5 GB。你可以在設定裡更改上限、關掉或全部刪除。你的字詞、設定和錄音都放在 `~/Library/Application Support/Whisper Ultra`，不會傳到任何地方。

**移除：** 結束 App 後，刪除「應用程式」裡的 Whisper Ultra，以及 `~/Library/Application Support/Whisper Ultra`（你的字詞和錄音）。語音模型在 `~/Library/Application Support/FluidAudio/Models` 裡，名稱是 `cohere-transcribe-2.0-nano`、`whisper-ultra-voice` 和 `whisper-ultra-isolate`。

## License

Apache-2.0, see [LICENSE](LICENSE). Code and models by others are listed in [THIRD-PARTY.md](THIRD-PARTY.md). Whisper Ultra has nothing to do with OpenAI's Whisper and doesn't use it: the name is about whispering.
