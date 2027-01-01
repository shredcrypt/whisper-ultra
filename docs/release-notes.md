Hey y'all, this version hears you better in loud places, and it catches far more of your last words when you let go of the key early.

**Already have 1.3 or 1.4?** Do nothing: it updates by itself while you're away from the Mac. Want it now? Open its window and click **Update**.

**Still on 1.2 or older?** Open its window, click **Update**, then **Reopen**.

**New here?** Open Terminal, paste this line, press Return.

```
curl -fsSL https://raw.githubusercontent.com/shredcrypt/whisper-ultra/main/scripts/get.sh | zsh
```

You need a Mac with Apple Silicon and macOS 26 or newer. (Use the line and not the zip below: macOS blocks a copy downloaded in the browser, because the app isn't registered with Apple.)

**New**

- **Fewer wrong words in loud places.** When it isn't sure of a sentence, it reads it once more from four versions of your recording and picks the words that fit all of them. With background noise in my tests: 32.3% wrong words instead of 34.6% (such a sentence takes about 0.6 seconds instead of 0.3, and quiet places stay as fast as before).
- **Let go a little early and it keeps listening.** If you're still talking when the key comes up, it waits for the end of your sentence, up to 1.2 seconds (with the key let go 0.6 seconds too early, 16 of 24 dictations had every word, instead of 5).
- **Short phrases get typed.** The noise filter used to hold some of them back.
- **Find any recording.** Every dictation in the History has a button that shows its recording in the Finder.
- **Messages get out of your way.** They close by themselves after 1.5 to 3 seconds, or as soon as you click anywhere.
- **The full-size speech model, if you want to try it.** Choose it in the settings (it needs about 8 GB of free disk space and takes about 30 seconds per dictation, so the small one stays the standard).
