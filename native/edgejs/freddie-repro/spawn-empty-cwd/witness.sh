#!/bin/sh
# usage: witness.sh <fx binary>; prints the CWD_RESULT line: status 0 and the current directory as out
HERE=$(cd "$(dirname "$0")" && pwd)
D=$(mktemp -d)
HOME="$D" timeout -s KILL 60 "$1" run-code --file "$HERE/body.mjs" --permission-mode yolo 2>&1 | sed 's/\\n/ /g; s/\\"/"/g' | grep -o 'CWD_RESULT {[^}]*}'
rm -rf "$D"
