# Whisper Ultra

Hey y'all! Whisper Ultra turns your voice into text on your Mac faster than anything else I've used, and it understands you even when you whisper in a loud café. Hold right ⌥, talk, let go: your words are typed where the cursor is, about a fifth of a second later.

Everything happens on your Mac. No account, no cloud, no subscription, and your voice never leaves the computer.

![Live preview while speaking](docs/preview.png)

## What it does

- **Hold to talk, or tap to start and tap again to finish.** Escape cancels. The key works again the moment you let go, so you can carry on while the last text is still landing.
- **Live preview.** You see your words while you speak. Lighter words are still settling, and a dotted orange line marks a word it isn't sure about.
- **Whispers.** In a quiet room or a noisy café. The Mac's own microphone is turned all the way up while you talk and put back afterwards.
- **You can talk right away.** For 2 minutes after a dictation it also has the 0.4 seconds before you pressed the key, so nothing at the start is lost. After a longer break, start talking when the bars light up: usually within 0.1 seconds, now and then 0.3 (the microphone is off in between, so it doesn't listen all day). You can keep it ready longer, or always, in Settings.
- **Your last word stays whole.** After you let go it listens on until you're really done, so a final "t" or "k" is still there.
- **Lists write themselves.** Say "grocery list, milk, eggs and bread" and you get bullets. Say "one, call the bank, two, send the invoice" and you get a numbered list.
- **Only your voice.** It gets to know how you sound and leaves out what other people say, so the table next to you doesn't end up in your text. Where music is playing it goes further: it pulls your voice out of the song, so the lyrics stay out too. It keeps getting better with dictations where yours is the only voice. Want a friend to try it? Turn off "Only my voice" in the menu bar or in Settings.
- **It learns from your edits.** Fix a misheard name right where you dictated it, it gets it right the next time, and a small pop-up tells you what it learned. The moment your cursor leaves the word, it looks. It can tell a mishearing from you changing your mind: "Pemans" → "Pamance" counts, "Monday" → "Tuesday" doesn't (and it tells you that nothing was learned).
- **History with a box under every text.** Type what you really meant, press Return, and it tells you what it learned. You can undo it.
- **Your names, spelled right.** It listens for the names in your dictionary in the sound itself. Misspellings you add, or that it learned from your fixes, are also changed in the finished text.
- **Say it wrong, fix it out loud.** "Meet at 3, wait no, 4" becomes "Meet at 4". "Scratch that" takes back the last sentence. What you took back stays in the history.
- **Voice snippets.** Say "insert my email" and it types your address, also in the middle of a sentence (so pick a phrase you never say otherwise).
- **Spacing and capitals that fit** the sentence you're in, numbers as digits, no "um" and "uh", no "I I think" or a sentence you started twice.
- **Moving over?** It picks up your dictionary and snippets from Wispr Flow, Handy and T3 Code (it only reads them and changes nothing there). There's room for 100 words and 100 snippets; if some of yours don't fit, it tells you.

![History with a correction box under every text](docs/history.png)

## Install

You need a Mac with Apple Silicon (M1 or newer), macOS 26 or newer, and Apple's free command line tools (`xcode-select --install`). The full Xcode works too, but you don't need it.

```
git clone https://github.com/shredcrypt/whisper-ultra.git
cd whisper-ultra
scripts/install.sh
open "/Applications/Whisper Ultra.app"
```

The script builds the app, puts it in Applications and downloads the speech model (about 450 MB, once). On its first start the app gets two more small models: one that tells voices apart (13 MB) and one that pulls yours out of music (57 MB). Then the app shows you two things to allow:

1. **Microphone**, so it can hear you.
2. **Accessibility** (in System Settings), so the key works in every app and the text lands where you type.

It sits in the menu bar and opens at login (you can switch that off in Settings).

**To update:** `git pull`, run `scripts/install.sh` again, then quit and reopen the app. The line at the top of its window turns green when you have the latest version. Without an Apple signing certificate you allow both things again after an update (macOS then sees every build as a new app). Use the "Open Settings" button in the app for that: it clears the old entry first, which otherwise looks switched on but does nothing. If you have Xcode, a free certificate from Xcode → Settings → Accounts saves you this step.

**To remove it:** quit it and delete the app, `~/Library/Application Support/Whisper Ultra` (your words and recordings) and, in `~/Library/Application Support/FluidAudio/Models`, the folders `cohere-transcribe-2.0-nano`, `whisper-ultra-voice` and `whisper-ultra-isolate` (the models). If you tried the Parakeet models too, their folders are in the same place. The log is in `~/Library/Logs/Whisper Ultra`.

## Your data

- Your words, settings and recordings live in `~/Library/Application Support/Whisper Ultra`, readable only by your user account. The only things the app downloads are the speech model and the two small voice models. When you open its window it also reads the newest version number from this page, so it can tell you in green or red whether yours is the latest. Nothing about you is sent along.
- **Recordings are on by default** (so you can play a dictation back, and so your corrections have the real sound next to them). They take about 1 MB a minute and stop at 5 GB. Change the limit, turn them off or delete them all in Settings. The oldest go first; ones you corrected stay.
- What it knows about your voice is in two files in that folder: `voice-profile.json` (a list of numbers) and `voice-keys.json` (up to six 3-second samples of you, the clearest ones so far, which it needs to find you in loud music). They never leave your Mac. "Learn my voice again" in Settings clears both. While "Only my voice" is off, nothing is learned from voices or edits (so a friend trying the app doesn't leave their voice or their names behind).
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
| First words on screen after pressing the key | about 0.5 s |
| Memory while loaded and dictating, also after talking for over a minute, with "Only my voice" on | 62–119 MB (about 160 MB for a moment right after loading) |
| In a loud place, while the third voice model is working | up to 262 MB (given back after three dictations in a quiet place) |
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

| "Only my voice" with loud music: my dictations mixed with recordings from a real café, songs and all | with | without |
|---|---|---|
| Nobody dictating, only the café and its songs, 30 recordings: something was typed | **0** | 25 |
| Music a little louder than me (2 dB), 34 dictations: wrong words / held back as unsure | 11.9% / 1 | 11.6% / 0 |
| Music much louder than me (7 dB), 34 dictations: wrong words / held back as unsure | 19.1% / 4 | 23.8% / 1 |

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
- Learning means names and spellings. The speech model itself doesn't change (that needs hours of corrected recordings; every correction is kept next to its sound, so that door is open).
- Self-corrections, lists and learning are English only (their rules are written for English). Dictation itself works in 14 languages, or 25 European ones with Parakeet v3.

## How it works

1. **Microphone → clean sound.** 16 kHz, rumble below 80 Hz removed, then quiet speech is lifted by up to 60 dB with a soft limit. There's no noise remover on purpose (they delete the soft consonants of a whisper).
2. **Speech model.** Cohere Transcribe 2.0 Nano runs on the Mac's Neural Engine through a trimmed, extended copy of [FluidAudio](https://github.com/FluidInference/FluidAudio). Work starts while you're still talking, so there's little left to do when you let go.
3. **Names.** Wherever a dictionary name could start, the model tries to spell it and its own probabilities decide if it fits the sound. Only a name that fits from start to end is kept.
4. **Long talks** are cut at pauses, so letting go only reads the last few seconds.
5. **Voices.** Two small models listen along: one hears who speaks when, the other turns each voice into 256 numbers and compares them with yours. What is surely somebody else is silenced before the speech model reads it.
6. **Loud places.** When the room itself is loud, a third model ([VoxLock](https://github.com/arbazsiddiqui/voxlock), which I trained further on songs, whispers and laptop microphones) follows your voice while you talk. The speech model hears the original only while you speak, and next to nothing in between. In a quiet place it isn't loaded, and after three quiet dictations its memory is free again.
7. **Noise.** Unsure text is held back and stays in the history, and a model that gets stuck repeating itself is stopped.
8. **Writing rules** for numbers, lists, self-corrections, snippets and spacing. Plain code, no chatbot rewriting you (an optional tidy-up by Apple's text model on your Mac is off by default, because it adds a second or two).
9. **Paste.** Your clipboard is put back afterwards, and if there was no text box, it tells you.

## Checks

`scripts/check.sh` tests the rules, learning, names, voices, pasting and the history window in about two minutes. It needs no microphone and types nowhere (the people in the voice test are the Mac's own computer voices, written to files). Nothing pops up on your screen while it runs. With your own recordings, `WhisperUltraCheck` measures more: `live`, `long`, `names`, `mine`, `volume`, `own`, `own-live`, `loud`.

## License

Apache-2.0, see [LICENSE](LICENSE). Code and models by others are listed in [THIRD-PARTY.md](THIRD-PARTY.md). Whisper Ultra has nothing to do with OpenAI's Whisper and doesn't use it: the name is about whispering.
