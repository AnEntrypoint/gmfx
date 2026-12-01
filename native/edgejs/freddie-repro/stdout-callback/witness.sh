#!/bin/sh
FX=$1
D=$(dirname "$0")
OUT=$(timeout -s KILL 60 "$FX" js --permission-mode auto "$D/body.mjs" 2>&1)
if printf '%s\n' "$OUT" | grep -qF 'HCB1 null' && printf '%s\n' "$OUT" | grep -qF 'HCB2 null'; then echo STDOUT_CALLBACK_OK; else echo "STDOUT_CALLBACK_FAIL"; printf '%s\n' "$OUT" | head -n 5 | cut -c1-200; fi
exit 0
