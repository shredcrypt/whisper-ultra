#!/bin/zsh
# Every check that needs neither a person nor test recordings. Shows nothing on the screen and types nowhere.
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release 2>&1 | grep -E "error:|Compiling|Build complete" | tail -3
# Independent checks at the same time, each with its own empty folder; every one has to be right. The two that also measure speed come last.
free=$(( $(df -k "$HOME" | tail -1 | awk '{print $4}') / 1000000 ))
if (( free < 3 )); then echo "WRONG   only $free GB free on the disk: the speech model needs 3 to get ready, and recordings are not saved below 2"; exit 1; fi
out=$(mktemp -d); pids=(); names=(); trap '[[ -d $out ]] && rm -rf "${out:?}"' EXIT
run() { names+=($1); mkdir $out/$1.home; (export WHISPER_ULTRA_HOME=$out/$1.home; "${@:2}" > $out/$1 2>&1) & pids+=($!); }
for k in 1 2 3 4; do run rules-$k .build/release/WhisperUltraCheck rules $k/4; done
run rules-rest .build/release/WhisperUltraCheck rules rest
run learning .build/release/WhisperUltraCheck learn
run voice-2 .build/release/WhisperUltraCheck voice 2
run chinese .build/release/WhisperUltraCheck chinese
run languages .build/release/WhisperUltraCheck languages
run texts .build/release/WhisperUltraCheck texts Sources
run paste .build/release/WhisperUltra --check-paste
run history .build/release/WhisperUltra --check-history
bad=0
# The app compares version numbers, so changed code needs a higher one than the code on GitHub.
if git rev-parse -q --verify origin/main >/dev/null && ! git diff --quiet origin/main -- Sources Vendor Package.swift; then
  old=$(git show origin/main:Info.plist | plutil -extract CFBundleShortVersionString raw -); new=$(plutil -extract CFBundleShortVersionString raw Info.plist)
  if [[ $old == $new || $(printf '%s\n' $old $new | sort -V | tail -1) != $new ]]; then echo "WRONG   raise CFBundleShortVersionString in Info.plist: GitHub has $old, here is $new"; bad=1; fi
fi
done_with() { for i in {1..$#pids}; do wait $pids[i] || bad=1; cat $out/$names[i]; done; pids=(); names=() }
done_with
run names .build/release/WhisperUltraCheck hints
run voice-1 .build/release/WhisperUltraCheck voice 1
done_with
exit $bad
