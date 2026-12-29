# Whisper Ultra on the iPhone

Apple does not let anyone replace the microphone key of its keyboard. This is the closest thing: a second keyboard that only listens.

1. Tap the globe below Apple's keyboard. It listens at once.
2. Talk.
3. Tap the big key, anywhere on it. The text is typed and Apple's keyboard is back.

Speech is turned into text on the iPhone, with Cohere 2 Nano (435 MB). Repeats, false starts and what you take back are left out, and spoken lists are typed as lists, the same as on the Mac; "new line" and "new paragraph" do what they say (English for now). The app keeps your last dictations and shows what was left out under "You said". Nothing is sent anywhere. While you talk, a temporary copy of the sound stays on the iPhone, so a crash or an empty battery loses nothing. It is deleted as soon as the text is there, and after three days at the latest.

On an iPhone 17: listening 0.3 to 0.8 s after the globe, text about 0.2 s after the tap. When iOS has ended the keyboard, the model is back in 0.6 s. The key counts from the moment the finger touches it. Only the first start after an installation or an update of iOS takes longer (about half a minute), because iOS prepares the model for the iPhone; what is said meanwhile is kept.

## Install

`ios/install.sh`, with the iPhone connected, Developer Mode on and Xcode signed in. It needs `brew install xcodegen`. With a free Apple account the app runs for 7 days at a time; `ios/install.sh renew` renews it when it is about to run out and the iPhone is near, so it can run on a schedule (with the Mac unlocked: Xcode cannot read the Apple account otherwise). It only sends a new profile and leaves the app as it is, so the long first start doesn't come back. From 36 hours before the end, the Mac and the keyboard both say so if it could not be renewed.

## Good to know

- iOS only lets a keyboard use the microphone with Full Access.
- Password fields and some banking apps only allow Apple's keyboard.
- Recording in a keyboard goes through a hidden web view, the one way that works today. Apple does not document it and could close it.
- `Full stops and commas` in the app leaves them out of what is typed. iOS doesn't tell a keyboard which app it is in, so it counts for all of them.
- The keyboard button at the top left goes back without typing. Nothing said is thrown away: `Type my last words` offers it for an hour, until you dictate something else, and the app lists it.
