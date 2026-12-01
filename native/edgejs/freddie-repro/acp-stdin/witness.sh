#!/bin/sh
FX=$1
OUT=$(timeout -s KILL 60 "$FX" freddie --js-root /workspace/freddie --permission-mode yolo --profile acp < /dev/null 2>&1)
RC=$?
if [ $RC -eq 0 ] && ! printf '%s' "$OUT" | grep -q "Node.js v"; then echo "ACP_STDIN_OK rc=$RC"; else echo "ACP_STDIN_FAIL rc=$RC"; printf '%s\n' "$OUT" | tail -n 12 | cut -c1-300; fi
