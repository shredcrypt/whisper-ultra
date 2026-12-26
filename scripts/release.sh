#!/bin/zsh
# Makes build/Whisper-Ultra.zip, the app that scripts/get.sh installs. --publish also puts it on GitHub, for the commit that is on main there.
# The key it is signed with stays in a keychain of its own on the maintainer's Mac. It is the same for every release, so macOS keeps the permissions after an update.
set -euo pipefail
cd "${0:A:h}/.."
keys=~/Library/Keychains/whisper-ultra-release.keychain-db; signer=$(sed -n 's/.*signer=\([0-9A-F]*\).*/\1/p' scripts/get.sh)
[[ -f $keys ]] || { echo "The release key is not on this Mac. For your own copy use scripts/install.sh."; exit 1; }
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
if [[ "${1:-}" == "--publish" ]]; then
  git fetch -q origin main
  [[ -z "$(git status --porcelain)" && $(git rev-parse HEAD) == $(git rev-parse origin/main) ]] || { echo "Commit and push first: the release has to be exactly what is on GitHub."; exit 1; }
fi
scripts/install.sh --build-only
app="build/release/Whisper Ultra.app"; rm -rf build/release build/Whisper-Ultra.zip; mkdir -p build/release
ditto "build/Whisper Ultra.app" "$app"
# The build may carry the maintainer's own certificate, with a name and an email in it. Signing over it leaves pieces behind, so it goes first.
codesign --remove-signature "$app"
strip -x "$app/Contents/MacOS/WhisperUltra"
plutil -replace WhisperUltraRelease -bool true "$app/Contents/Info.plist"
security unlock-keychain -p "$(security find-generic-password -s 'Whisper Ultra release signing' -w)" $keys
codesign --force --options runtime --timestamp=none --entitlements scripts/app.entitlements --keychain $keys -s $signer "$app"
codesign --verify --strict -R="identifier \"io.github.shredcrypt.whisper-ultra\" and certificate leaf = H\"$signer\"" "$app"
# Nothing of the Mac it was built on may be in there.
for word in "/Users/" "Apple Development" "$(id -un)" "$(id -F | cut -d' ' -f1)" "$(id -F | awk '{print $NF}')" ${$(git config --global user.email || true):-/Users/}; do
  if grep -rqaiF -- "$word" "$app"; then echo "The app contains something personal, so it was not packed."; exit 1; fi
done
# What the copies out there compare themselves with.
cp "$app/Contents/Info.plist" build/version.plist
ditto -c -k --norsrc --noextattr --keepParent "$app" build/Whisper-Ultra.zip
echo "build/Whisper-Ultra.zip: version $version, $(du -h build/Whisper-Ultra.zip | cut -f1 | tr -d ' ')"
if [[ "${1:-}" == "--publish" ]]; then
  gh release create "v$version" build/Whisper-Ultra.zip build/version.plist --latest --target "$(git rev-parse HEAD)" --title "Whisper Ultra $version" --notes-file "docs/release-notes.md"
fi
