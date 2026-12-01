#!/bin/sh
FX=$1
OUT=$(timeout -s KILL 60 "$FX" freddie --js-root /workspace/fx/fx/native/edgejs/freddie-repro/filehandle-read demo 2>&1)
RC=$?
echo "FILEHANDLE_READ_RC $RC"
echo "$OUT" | grep -a "FH_READ" || echo "$OUT" | head -c 600
echo
