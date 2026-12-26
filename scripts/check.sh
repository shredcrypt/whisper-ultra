#!/bin/zsh
# Every check that needs neither a person nor test recordings. Shows nothing on the screen and types nowhere.
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release 2>&1 | grep -E "error:|Compiling|Build complete" | tail -3
# Independent checks at the same time, each with its own empty folder; every one has to be right. The two that also measure speed come last.
out=$(mktemp -d); pids=(); names=()
run() { names+=($1); (export WHISPER_ULTRA_HOME=$(mktemp -d); "${@:2}" > $out/$1 2>&1) & pids+=($!); }
run rules .build/release/WhisperUltraCheck rules
run learning .build/release/WhisperUltraCheck learn
run voice-2 .build/release/WhisperUltraCheck voice 2
run chinese .build/release/WhisperUltraCheck chinese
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
