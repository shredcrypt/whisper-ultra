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
# Preserve the Info.plist build prefix so numeric build comparison works while still making every install distinct for reopen detection.
plist_build=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Info.plist 2>/dev/null || echo "1")
plutil -replace CFBundleVersion -string "${plist_build}.$(date -u +%Y%m%d.%H%M%S)" "$app/Contents/Info.plist"
if git_commit=$(git rev-parse --short HEAD 2>/dev/null) && [[ -n "$git_commit" ]]; then
  plutil -replace WhisperUltraCommit -string "$git_commit" "$app/Contents/Info.plist"
fi
if [[ ! -f build/AppIcon.icns ]]; then swift scripts/icon.swift build/AppIcon.iconset; iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns; fi
cp build/AppIcon.icns LICENSE THIRD-PARTY.md Resources/Tidy.model scripts/get.sh "$app/Contents/Resources/"
mkdir "$app/Contents/Resources/en.lproj"; cp -R scripts/zh-Hant.lproj "$app/Contents/Resources/"
cp Vendor/FluidAudio/LICENSE "$app/Contents/Resources/FluidAudio-LICENSE.txt"
find_signing_id() {
  local ids id
  ids=$(security find-identity -v -p codesigning 2>/dev/null || true)
  id=$(printf '%s\n' "$ids" | awk '/Apple Development/{print $2; exit}')
  if [[ -z "$id" ]]; then
    id=$(printf '%s\n' "$ids" | awk '/Whisper Ultra Local Signing/{print $2; exit}')
  fi
  printf '%s' "$id"
}
ensure_local_signing_cert() {
  local kc="$HOME/Library/Keychains/login.keychain-db"
  [[ -f "$kc" ]] || { echo "Warning: login keychain not found at $kc; skipping local signing cert." >&2; return 1; }
  local tmp pass
  tmp=$(mktemp -d)
  chmod 700 "$tmp"
  {
    # Only reuse an existing cert if a matching private key identity is also present in the keychain (find-identity without -v lists untrusted identities that have private keys).
    if security find-identity -p codesigning "$kc" 2>/dev/null | grep -q "Whisper Ultra Local Signing" \
      && security find-certificate -c "Whisper Ultra Local Signing" -p "$kc" > "$tmp/existing.pem" 2>/dev/null \
      && [[ -s "$tmp/existing.pem" ]]; then
      echo "Trusting existing local signing certificate so macOS keeps your Microphone and Accessibility permissions across updates..."
      if ! security add-trusted-cert -r trustAsRoot -p codeSign -k "$kc" "$tmp/existing.pem"; then
        echo "Warning: could not trust existing local signing certificate; falling back to ad-hoc signing." >&2
        return 1
      fi
      return 0
    fi
    cat > "$tmp/cert.cnf" <<'EOF'
[req]
distinguished_name = dn
x509_extensions = v3_codesign
prompt = no
[dn]
CN = Whisper Ultra Local Signing
[v3_codesign]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF
    echo "Creating a one-time local signing certificate so macOS keeps your Microphone and Accessibility permissions across all future updates..."
    # Use macOS bundled /usr/bin/openssl (LibreSSL) so Homebrew OpenSSL 3 PKCS#12 ciphers cannot break security import.
    pass=$(/usr/bin/openssl rand -hex 16) || return 1
    (
      umask 077
      /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -keyout "$tmp/key.pem" -out "$tmp/cert.pem" -days 7300 -config "$tmp/cert.cnf" 2>/dev/null \
        && P12_PASS="$pass" /usr/bin/openssl pkcs12 -export -out "$tmp/cert.p12" -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -passout env:P12_PASS 2>/dev/null
    ) || { echo "Warning: failed to generate local signing certificate." >&2; return 1; }
    if ! security import "$tmp/cert.p12" -k "$kc" -P "$pass" -T /usr/bin/codesign >/dev/null; then
      echo "Warning: failed to import local signing certificate into login keychain." >&2
      return 1
    fi
    if ! security add-trusted-cert -r trustAsRoot -p codeSign -k "$kc" "$tmp/cert.pem"; then
      echo "Warning: failed to trust local signing certificate for code signing." >&2
      return 1
    fi
  } always {
    rm -rf "$tmp"
  }
}
id=$(find_signing_id)
if [[ -z "$id" && "${1:-}" != "--build-only" ]]; then
  ensure_local_signing_cert || true
  id=$(find_signing_id)
fi
# With a persistent certificate the designated requirement stays identical across updates, so macOS keeps Microphone and Accessibility permissions valid.
if [[ -n "$id" ]]; then
  codesign --force --options runtime --timestamp=none --entitlements scripts/app.entitlements -s "$id" "$app"
else
  codesign --force --options runtime --entitlements scripts/app.entitlements -s - "$app"
fi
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
