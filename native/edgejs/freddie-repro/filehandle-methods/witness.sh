#!/bin/sh
# usage: witness.sh <fx binary>; runs every FileHandle method on a temp file and prints FH_RESULT
HERE=$(cd "$(dirname "$0")" && pwd)
D=$(mktemp -d)
cd "$D" && HOME="$D" timeout -s KILL 60 "$1" run-code --file "$HERE/body.mjs" --permission-mode yolo 2>&1 | sed 's/\\n/ /g; s/\\"/"/g' | grep -o 'FH_RESULT {.*'
cd / && rm -rf "$D"
