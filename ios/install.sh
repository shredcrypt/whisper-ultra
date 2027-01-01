#!/bin/zsh
# Puts Whisper Ultra on your own iPhone, with this Mac's speech model and settings.
#   ios/install.sh           builds, installs, copies the model and the settings
#   ios/install.sh later     the scheduled renewal installs this version as soon as the iPhone is near and the Mac unlocked
#   ios/install.sh renew     does nothing unless the app is about to expire and the iPhone is near. Only sends a new profile and the settings, the app stays as it is
# Needs Xcode signed in to an Apple account (Xcode > Settings > Apple Accounts). A free account is enough; its apps run for 7 days at a time.
# The first time, open WhisperUltraPhone.xcodeproj and look at Signing & Capabilities of the app and of the keyboard: only that registers the app group.
set -euo pipefail
cd "${0:A:h}"
export PATH=/opt/homebrew/bin:$PATH
APP=io.github.shredcrypt.whisper-ultra.phone GROUP=group.io.github.shredcrypt.whisper-ultra
MODE=${1:-} OUT="$HOME/Library/Caches/Whisper Ultra Phone"; mkdir -p $OUT
BUILT=$OUT/Build/Products/Release-iphoneos/WhisperUltra.app
say() { echo "$(date '+%F %T') $*" }
# On a schedule nobody reads the log, so before the app stops working the reason is shown on the Mac. At most every 6 hours.
fail() {
  say "$1"
  [[ $MODE == (renew|update) ]] && (( $(left) < 36 * 3600 )) && [[ -z $(find $OUT/warned -mmin -360 2>/dev/null) ]] || return 0
  touch $OUT/warned; local h=$(( $(left) / 3600 ))
  osascript -e 'on run a' -e 'display notification (item 2 of a) with title (item 1 of a) sound name "default"' -e 'end run' \
    "$( (( h > 0 )) && echo "Whisper Ultra on your iPhone stops in $h h" || echo "Whisper Ultra on your iPhone needs renewing" )" "$2" || true
}
[[ $MODE == later ]] && { touch $OUT/update; say "installs as soon as the iPhone is near"; exit 0 }
locked() { [[ $(ioreg -n Root -d1) == *'"CGSSessionScreenIsLocked"=Yes'* ]] }
if [[ $MODE == renew && -f $OUT/update ]] && ! locked; then MODE=update; fi
trap 'fail "failed at line $LINENO" "The renewal did not work. Run ios/install.sh to see why."' ZERR

# When the app that was installed last stops working, in seconds from now.
left() {
  local f=$OUT/expires; [[ -f $f ]] || { echo 0; return }
  echo $(( $(<$f) - $(date +%s) ))
}
if [[ $MODE == renew ]]; then (( $(left) > 0 && $(left) > 3 * 86400 )) && [[ ! -f $OUT/untold ]] && exit 0; fi

# The iPhone, by cable or on the same Wi-Fi.
J=$(mktemp); xcrun devicectl list devices -q -j $J > /dev/null
ID=$(python3 -I - $J ${WHISPER_ULTRA_IPHONE:-} <<'P'
import json,sys
want=sys.argv[2] if len(sys.argv)>2 else None
for d in json.load(open(sys.argv[1]))['result']['devices']:
    h,c=d['hardwareProperties'],d['connectionProperties']
    if h.get('platform')=='iOS' and h.get('reality')=='physical' and c.get('pairingState')=='paired' and c.get('tunnelState')!='unavailable' and want in (None,h['udid']): print(h['udid']); break
P
)
[[ -n $ID ]] || { fail "no iPhone in reach" "Put the iPhone near this Mac and unlock it, or connect the cable. It renews by itself."; [[ $MODE == (renew|update) ]] && exit 0; exit 2 }

TEAM=${WHISPER_ULTRA_TEAM:-$(security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject -nameopt multiline | sed -n 's/ *organizationalUnitName *= *//p' | head -1)}
# A new profile gives new days; Xcode keeps an old one until it has run out.
for f in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles/"*.mobileprovision(N); do
  security cms -D -i $f 2>/dev/null | grep "$APP" > /dev/null && [[ -n $(find $f -mtime +1) ]] && rm -f $f
done
command -v xcodegen > /dev/null || { fail "xcodegen is missing: brew install xcodegen" "xcodegen is missing. In Terminal: brew install xcodegen"; exit 3 }
build() {   # build <project> <folder for the result>
  xcodebuild -project $1.xcodeproj -scheme ${1:t} -configuration Release -destination "id=$ID" -derivedDataPath $2 COMPILER_INDEX_STORE_ENABLE=NO \
    WHISPER_ULTRA_TEAM=$TEAM -allowProvisioningUpdates -allowProvisioningDeviceRegistration build > $OUT/build.log 2>&1 && return 0
  if locked && grep "No Accounts" $OUT/build.log > /dev/null; then
    fail "the Mac is locked, and Xcode cannot read the Apple account then" "Unlock this Mac with the iPhone near. It renews by itself."
    [[ $MODE == renew ]] && exit 0; exit 6
  fi
  grep "error:" $OUT/build.log | sort -u | head -5 || true
  fail "the build did not work" "Mostly Xcode wants you to sign in again: Xcode > Settings > Apple Accounts."; exit 4
}
signer() { local d=$(mktemp -d); (cd $d; codesign -d --extract-certificates $1 2>/dev/null; shasum codesign0 | cut -d' ' -f1); rm -rf "${d:?}" }
copy() { xcrun devicectl device copy to -q --device $ID --domain-type appGroupDataContainer --domain-identifier $GROUP --source $1 --destination $2 }
# The date for the keyboard, which warns before the end. When it cannot be copied now, the next renewal tries again.
tell() { touch $OUT/untold; copy $OUT/expires "Library/Application Support/Whisper Ultra/works-until" && rm -f $OUT/untold || say "the iPhone was not told the new date" }
finished() { [[ -f $OUT/untold ]] && say "done, but the iPhone still has the old date. ios/install.sh renew tells it the new one" || say "done" }
works() {   # works <profile>: writes down until when, here and on the iPhone
  security cms -D -i $1 2>/dev/null | plutil -extract ExpirationDate raw - | xargs -I{} date -juf "%Y-%m-%dT%H:%M:%SZ" {} +%s > $OUT/expires
  tell
  say "works until $(date -r $(<$OUT/expires) '+%a %d %b %H:%M')"
}

# The words and names this Mac has learned.
S="$HOME/Library/Application Support/Whisper Ultra/settings.json"
settings() { [[ -f $S ]] || return 0; copy $S "Library/Application Support/Whisper Ultra/settings.json" && say "settings copied" || say "settings not copied" }

# Renewed the last time, only the date did not get there.
if [[ $MODE == renew ]] && (( $(left) > 3 * 86400 )); then tell; finished; exit 0; fi

# iOS runs the app with any valid profile for it and its certificate. Installing the app again would move the keyboard to a new folder,
# and iOS would prepare the speech model all over: 27 seconds, just when somebody wants to say something.
if [[ $MODE == renew && -f $OUT/signer ]]; then
  say "getting a new profile"
  (cd Renewal; xcodegen generate -q); build Renewal/Renewal $OUT/Renewal
  P=$OUT/Renewal/Build/Products/Release-iphoneos
  if [[ $(<$OUT/signer) == $(signer $P/App.app) ]]; then
    xcrun devicectl device profile install -q --device $ID $P/{App,Keyboard}.app/embedded.mobileprovision > /dev/null && { works $P/App.app/embedded.mobileprovision; settings; finished; exit 0 }
    say "the iPhone did not take it, installing instead"
  else say "there is a new certificate, installing instead"; fi
fi
say "building"
xcodegen generate -q
build WhisperUltraPhone $OUT
say "installing"
xcrun devicectl device install app -q --device $ID $BUILT || { fail "the iPhone did not take the app" "Unlock the iPhone and keep it near this Mac. It renews by itself."; exit 5 }
rm -f $OUT/update
signer $BUILT > $OUT/signer
works $BUILT/embedded.mobileprovision
rm -rf "${OUT:?}/Build"          # half a gigabyte, and quickly built again

settings
M="$HOME/Library/Application Support/FluidAudio/Models/cohere-transcribe-2.0-nano"
if [[ -z $MODE && -d $M ]]; then
  # Half a model looks like a whole one. So the iPhone is told before and after, and downloads it when the second word never came.
  mark() { echo $1 > $OUT/copied; copy $OUT/copied "Library/Application Support/FluidAudio/Models/copied" }
  mark no && copy $M "Library/Application Support/FluidAudio/Models/cohere-transcribe-2.0-nano" && mark yes && say "speech model copied" || say "speech model not copied, the app downloads it"
fi
finished
