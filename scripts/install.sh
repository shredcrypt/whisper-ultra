#!/bin/zsh
# Builds Whisper Ultra and puts it in /Applications. Never closes a running copy: the new version starts next time.
# --build-only: only makes build/Whisper Ultra.app
set -euo pipefail
cd "${0:A:h}/.."
[[ $(uname -m) == arm64 ]] || { echo "Whisper Ultra needs a Mac with Apple Silicon (M1 or newer)."; exit 1; }
(( $(sw_vers -productVersion | cut -d. -f1) >= 26 )) || { echo "Whisper Ultra needs macOS 26 or newer."; exit 1; }
xcrun --find swift >/dev/null 2>&1 || { echo "Install Apple's developer tools first: xcode-select --install"; exit 1; }
swift build -c release --product WhisperUltra
app="build/Whisper Ultra.app"; target="/Applications/Whisper Ultra.app"
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/WhisperUltra "$app/Contents/MacOS/WhisperUltra"
cp Info.plist "$app/Contents/Info.plist"
# Different for every install, so an open copy notices that a newer one is there.
plutil -replace CFBundleVersion -string "$(date -u +%Y%m%d.%H%M%S)" "$app/Contents/Info.plist"
if [[ ! -f build/AppIcon.icns ]]; then swift scripts/icon.swift build/AppIcon.iconset; iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns; fi
cp build/AppIcon.icns LICENSE THIRD-PARTY.md Resources/Tidy.model scripts/get.sh "$app/Contents/Resources/"
mkdir "$app/Contents/Resources/en.lproj"; cp -R scripts/zh-Hant.lproj "$app/Contents/Resources/"
cp Vendor/FluidAudio/LICENSE "$app/Contents/Resources/FluidAudio-LICENSE.txt"
id=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
# With a certificate the signature is the same every time, so the permissions you gave stay valid after an update.
codesign --force --options runtime --entitlements scripts/app.entitlements -s "${id:--}" "$app"
codesign --verify --strict "$app"
[[ "${1:-}" == "--build-only" ]] && exit 0
if [[ -d "$target" ]]; then
  running=0; pgrep -f "$target/Contents/MacOS/WhisperUltra" >/dev/null && running=1
  old=$(mktemp -d)/"Whisper Ultra.app"; mv "$target" "$old"
  if (( running )); then echo "Whisper Ultra is open. Quit it from its menu and open it again to use the new version."; fi
  if [[ -z "$id" ]]; then echo "Without a signing certificate you have to allow the microphone and the keyboard again after an update: open Whisper Ultra and follow \"To do\"."; fi
fi
cp -R "$app" /Applications/
echo "Getting the speech model ready. The first time it downloads about 450 MB, which can take a few minutes."
# Before the first start there are no settings yet; the app makes them itself when it opens.
if [[ ! -f "$HOME/Library/Application Support/Whisper Ultra/settings.json" ]]; then export WHISPER_ULTRA_HOME=$(mktemp -d); fi
if ! "$target/Contents/MacOS/WhisperUltra" --warm-up; then echo "The speech model is not ready yet. The app is installed: open it with an internet connection and it tries again."; fi
echo "Installed $target"
