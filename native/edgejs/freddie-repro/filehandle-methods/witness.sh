#!/bin/sh
FX=$1
OUT=$(timeout -s KILL 60 "$FX" freddie --js-root /workspace/fx/fx/native/edgejs/freddie-repro/filehandle-methods --permission-mode yolo demo 2>&1)
RC=$?
echo "$OUT" | grep -a "FH_METHODS" || echo "$OUT" | head -c 500
EXPECT='FH_METHODS {"text":"hello!!","readv":7,"writev":2,"mode":"640"}'
if [ $RC -eq 0 ] && printf '%s\n' "$OUT" | grep -qF "$EXPECT"; then echo "FILEHANDLE_METHODS_OK"; else echo "FILEHANDLE_METHODS_FAIL rc=$RC"; fi
