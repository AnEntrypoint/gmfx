#!/bin/sh
FX=$1
D=$(dirname "$0")
OUT=$(timeout -s KILL 60 "$FX" freddie --js-root "$D/root" --permission-mode yolo demo < /dev/null 2>&1)
if printf '%s\n' "$OUT" | grep -qF 'isBuffer=true' && printf '%s\n' "$OUT" | grep -qF 'chunk.indexOf("\\n")=2' && printf '%s\n' "$OUT" | grep -qF 'close 0'; then echo CHILD_BUFFER_OK; else echo CHILD_BUFFER_FAIL; printf '%s\n' "$OUT" | head -n 5 | cut -c1-200; fi
exit 0
