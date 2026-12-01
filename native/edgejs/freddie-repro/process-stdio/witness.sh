#!/bin/sh
# usage: witness.sh <fx binary>; expects STDIN[hello] and RAW_DONE written raw
FX=$1
OUT=$(printf 'hello' | timeout -s KILL 60 "$FX" freddie --js-root /workspace/fx/fx/native/edgejs/freddie-repro/process-stdio demo 2>&1)
RC=$?
echo "PROCESS_STDIO_RC $RC"
echo "$OUT" | head -c 600
echo
