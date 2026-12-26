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
run paste .build/release/WhisperUltra --check-paste
run history .build/release/WhisperUltra --check-history
bad=0
done_with() { for i in {1..$#pids}; do wait $pids[i] || bad=1; cat $out/$names[i]; done; pids=(); names=() }
done_with
run names .build/release/WhisperUltraCheck hints
run voice-1 .build/release/WhisperUltraCheck voice 1
done_with
exit $bad
