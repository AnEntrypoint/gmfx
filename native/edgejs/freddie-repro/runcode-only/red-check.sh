#!/bin/sh
D=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d)
printf '%s' '{"tools":[{"type":"function","function":{"name":"run_code"}}]}' > "$W/green.json"
printf '%s' '{"tools":[{"type":"function","function":{"name":"run_code"}},{"type":"function","function":{"name":"shell"}}]}' > "$W/red.json"
python3 -I "$D/check.py" "$W/green.json" wasm > "$W/green.out" 2>&1; g=$?
python3 -I "$D/check.py" "$W/red.json" wasm > "$W/red.out" 2>&1; r=$?
if [ $g = 0 ] && [ $r != 0 ]; then echo RED_CHECK_OK; cat "$W/red.out"; else echo RED_CHECK_FAIL green=$g red=$r; cat "$W/green.out" "$W/red.out"; exit 1; fi
