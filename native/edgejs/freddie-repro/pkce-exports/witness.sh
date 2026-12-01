#!/bin/sh
FX=$1
OUT=$(timeout -s KILL 60 "$FX" freddie --js-root /workspace/fx/fx/native/edgejs/freddie-repro/pkce-exports demo 2>&1)
RC=$?
echo "$OUT" | grep -a "PKCE_CHALLENGE" || echo "$OUT" | head -c 500
if [ $RC -eq 0 ] && printf '%s\n' "$OUT" | grep -qF "PKCE_CHALLENGE node"; then echo "PKCE_EXPORTS_OK"; else echo "PKCE_EXPORTS_FAIL rc=$RC"; fi
