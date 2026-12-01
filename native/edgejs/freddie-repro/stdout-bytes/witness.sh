#!/bin/sh
FX=$1
D=$(dirname "$0")
OUT=$(timeout -s KILL 60 "$FX" freddie --js-root "$D/root" demo < /dev/null 2>&1)
RC=$?
if [ $RC -eq 0 ] && printf '%s\n' "$OUT" | grep -qxF '{"ok":1}' && printf '%s\n' "$OUT" | grep -qxF 'é' && ! printf '%s' "$OUT" | grep -q '123,34'; then echo STDOUT_BYTES_OK; else echo "STDOUT_BYTES_FAIL rc=$RC"; printf '%s\n' "$OUT" | head -n 5 | cut -c1-200; fi
exit 0
