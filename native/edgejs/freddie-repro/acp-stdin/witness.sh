#!/bin/sh
FX=$1
OUT=$(timeout -s KILL 60 "$FX" freddie --js-root /workspace/freddie --permission-mode yolo --profile acp < /dev/null 2>&1)
RC=$?
echo "ACP_STDIN_RC $RC"
if printf '%s' "$OUT" | grep -q "cannot read property 'on'"; then echo "ACP_STDIN_FAIL the host process has no stdin"; else echo "ACP_STDIN_OK"; fi
printf '%s\n' "$OUT" | tail -n 6 | cut -c1-300
