#!/bin/zsh
# Installs or updates Whisper Ultra without building it:
#   curl -fsSL https://raw.githubusercontent.com/shredcrypt/whisper-ultra/main/scripts/get.sh | zsh
# The app runs the same script with --update when you press Update. Never closes a running copy, and never touches your words or settings.
main() {
  set -euo pipefail
  local from="${WHISPER_ULTRA_FROM:-https://github.com/shredcrypt/whisper-ultra/releases/latest/download/Whisper-Ultra.zip}"
  local signer=EF1F57D7E62B98F4AA49C5DACD6B75151EF091C3 name="Whisper Ultra.app" folder="${WHISPER_ULTRA_TO:-/Applications}" update=0
  # The app reads what goes wrong with --update and translates it itself.
  local zh=0; [[ "${1:-}" != --update && "$(defaults read -g AppleLanguages 2>/dev/null | sed -n 2p)" == *(zh-Hant|zh-TW|zh-HK|zh-MO|yue)* ]] && zh=1
  text() { if (( zh )); then print -r -- "$2"; else print -r -- "$1"; fi }
  fail() { text "$@" >&2; exit 1 }
  if [[ "${1:-}" == --update ]]; then update=1; folder="${2:h}"; fi
  [[ $(uname -m) == arm64 ]] || fail "Whisper Ultra needs a Mac with Apple Silicon (M1 or newer)." "Whisper Ultra 需要配備 Apple 晶片的 Mac（M1 或更新）。"
  (( $(sw_vers -productVersion | cut -d. -f1) >= 26 )) || fail "Whisper Ultra needs macOS 26 or newer. You can update in System Settings → General → Software Update." "Whisper Ultra 需要 macOS 26 或更新版本。請到「系統設定」→「一般」→「軟體更新」更新。"
  [[ -w "$folder" ]] || { (( update )) && fail "This account may not change apps in $folder." "這個帳號不能更改 $folder 裡的 App。"; folder="$HOME/Applications"; mkdir -p "$folder"; }
  local target="$folder/$name" tmp=$(mktemp -d)
  trap "rm -rf ${(q)tmp}" EXIT
  text "Downloading Whisper Ultra…" "正在下載 Whisper Ultra…"
  # With --retry, the curl of macOS can say that all went well when it did not, so the file counts.
  curl -fL --retry 3 --connect-timeout 20 $([[ -t 2 ]] && echo --progress-bar || echo -sS) -o "$tmp/app.zip" "$from" && [[ -s "$tmp/app.zip" ]] || fail "The download did not work. Check the internet connection and run this again." "下載失敗。請檢查網路連線，再執行一次。"
  ditto -x -k "$tmp/app.zip" "$tmp/new" 2>/dev/null && [[ -d "$tmp/new/$name" ]] || fail "The download is damaged. Run this again." "下載的檔案已損壞，請再執行一次。"
  # Only an app that was signed with the key of this project is put in place.
  codesign --verify --strict -R="identifier \"io.github.shredcrypt.whisper-ultra\" and certificate leaf = H\"$signer\"" "$tmp/new/$name" 2>/dev/null || fail "The download is not the real Whisper Ultra, so nothing was installed." "下載的不是真正的 Whisper Ultra，所以沒有安裝任何東西。"
  # The same version is there already, and it runs: nothing to do.
  local open=0; pgrep -f "$target/Contents/MacOS/WhisperUltra" >/dev/null && open=1
  if (( open && ! update )) && diff -rq "$tmp/new/$name" "$target" >/dev/null 2>&1; then
    text "The latest version is already installed and the app is open. If its window shows a Reopen button, click it." "已經安裝最新版本，App 也開著。如果視窗上有「重新打開」按鈕，請按一下。"
    [[ -n "${WHISPER_ULTRA_TO:-}" ]] || open "$target" --args --show
    return 0
  fi
  # The old one stays until the new one is complete, and comes back when that fails.
  ditto "$tmp/new/$name" "$folder/.Whisper Ultra new.app" || { rm -rf "$folder/.Whisper Ultra new.app"; fail "The app could not be copied to $folder. Check that the Mac has free space." "無法把 App 拷貝到 $folder。請確認 Mac 還有可用空間。"; }
  if [[ -d "$target" ]]; then
    mv "$target" "$tmp/old.app" 2>/dev/null || { rm -rf "$folder/.Whisper Ultra new.app"; fail "This account may not change apps in $folder." "這個帳號不能更改 $folder 裡的 App。"; }
  fi
  mv "$folder/.Whisper Ultra new.app" "$target" 2>/dev/null || { rm -rf "$folder/.Whisper Ultra new.app"; [[ -d "$tmp/old.app" ]] && mv "$tmp/old.app" "$target"; fail "The app could not be put into $folder." "無法把 App 放進 $folder。"; }
  text "Installed: $target" "已安裝：$target"
  (( update )) && return 0
  [[ -n "${WHISPER_ULTRA_TO:-}" ]] && return 0
  if (( open )); then text "It is still open in its old version. Click Reopen at the top of its window." "舊版本還開著。請按視窗上方的「重新打開」。"; else text "Now follow the steps in its window." "接著照視窗裡的步驟做就行了。"; fi
  open "$target" --args --show
}
main "$@"
