#!/bin/sh
FX=$1
WS=$(mktemp -d)
WS=$(cd "$WS" && pwd -P)
OUT=$(cd "$WS" && FX_WS="$WS" timeout -s KILL 60 "$FX" run-code --file /workspace/fx/fx/native/edgejs/freddie-repro/approve-inside/body.mjs --permission-mode ask --approve-inside-workspace 2>&1)
RC=$?
echo "$OUT" | head -c 900
echo
if [ $RC -eq 0 ] && printf '%s' "$OUT" | grep -q 'IN_WRITTEN OUT_DENIED' && [ -f "$WS/inside-approved.txt" ]; then echo "APPROVE_INSIDE_OK"; else echo "APPROVE_INSIDE_FAIL rc=$RC"; fi
rm -rf "$WS"
