#!/bin/sh
FX=$1
D=$(dirname "$0")
RUN=$(cat "$D/in.txt" | timeout -s KILL 60 "$FX" run-code --file "$D/rlbody.js" --permission-mode yolo 2>&1)
FRED=$(cat "$D/in.txt" | timeout -s KILL 60 "$FX" freddie --js-root "$D/root" demo 2>&1)
if printf '%s' "$RUN" | grep -qF '"value":["a","b"]' && printf '%s' "$FRED" | grep -qF 'READLINE_LINES ["a","b"]'; then echo READLINE_PIPE_OK; else echo "READLINE_PIPE_FAIL"; printf '%s\n' "$RUN" | tail -n 3 | cut -c1-240; printf '%s\n' "$FRED" | tail -n 3 | cut -c1-240; fi
exit 0
