Hey y'all, this version cleans up what you say as you say it, and from now on it keeps itself up to date.

**Already have it?** Open its window, click **Update**, then **Reopen**. This is the last time you have to (1.2 can't update by itself yet).

**New here?** Open Terminal, paste this line, press Return.

```
curl -fsSL https://raw.githubusercontent.com/shredcrypt/whisper-ultra/main/scripts/get.sh | zsh
```

You need a Mac with Apple Silicon and macOS 26 or newer. (Use the line and not the zip below: macOS blocks a copy downloaded in the browser, because the app isn't registered with Apple.)

**New**

- **Updates by itself.** It gets new versions and starts them while you're away from the Mac. Your words, settings and permissions stay. You can switch it off in Settings.
- **Repeats, false starts and words you take back are gone.** "I think we should, I think we should wait" becomes "I think we should wait". It only leaves words out, never adds any (English for now).
- **More lists write themselves**, also without saying "list" or "one, two".
- **Full stops and commas, or not.** Leave them out in chat apps, or everywhere.
- **Fixed:** two rare crashes when you corrected yourself out loud, and very long dictations that got slow.
- **iPhone, for people who build it themselves:** a keyboard that only listens. It's in the `ios` folder.
