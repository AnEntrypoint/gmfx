#!/bin/sh
FX=$1
printf 'line-one\nline-two\n' > /tmp/fx-filehandle-read.txt
OUT=$(timeout -s KILL 60 "$FX" freddie --js-root /workspace/fx/fx/native/edgejs/freddie-repro/filehandle-read demo 2>&1)
RC=$?
echo "$OUT" | grep -a "FH_READ" || echo "$OUT" | head -c 600
EXPECT='FH_READ 4 "line" 13 "one\nline-two\n"'
if [ $RC -eq 0 ] && printf '%s\n' "$OUT" | grep -qF "$EXPECT"; then echo "FILEHANDLE_READ_OK"; else echo "FILEHANDLE_READ_FAIL rc=$RC"; fi
