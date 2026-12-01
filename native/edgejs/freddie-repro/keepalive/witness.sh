#!/bin/sh
FX=$1
D=$(dirname "$0")
T=$(timeout -s KILL 60 "$FX" run-code --file "$D/timer.js" --permission-mode yolo < /dev/null 2>&1)
S=$(timeout -s KILL 60 "$FX" run-code --file "$D/spawnpipe.js" --permission-mode yolo < /dev/null 2>&1)
R=$(printf 'a\nb\n' | timeout -s KILL 60 "$FX" run-code --file "$D/readline.js" --permission-mode yolo 2>&1)
if printf '%s' "$T" | grep -qF 'TIMER_FIRED' && printf '%s' "$S" | grep -qF 'SPAWN_CLOSE code=0 out=\"hello-pipe' && printf '%s' "$R" | grep -qF 'RL_LINE b' && printf '%s' "$R" | grep -qF 'RL_CLOSE'; then echo KEEPALIVE_OK; else echo KEEPALIVE_FAIL; fi
exit 0
