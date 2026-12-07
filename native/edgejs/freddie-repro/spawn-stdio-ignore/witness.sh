#!/bin/sh
# usage: witness.sh <fx binary>; prints the child's fd 1 target when stdout is 'ignore'. Node gives /dev/null; fx gives a pipe (the open gap).
HERE=$(cd "$(dirname "$0")" && pwd)
D=$(mktemp -d)
HOME="$D" timeout -s KILL 60 "$1" run-code --file "$HERE/body.mjs" --permission-mode yolo 2>&1 | sed 's/\\n/ /g; s/\\"/"/g' | grep -o 'I17 {.*'
rm -rf "$D"
