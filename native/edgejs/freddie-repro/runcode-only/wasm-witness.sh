#!/bin/sh
FX_TERM_WASM=$1
D=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d)
timeout 200 node --experimental-wasm-jspi "$D/wasm-tools.mjs" "$FX_TERM_WASM" "$W/req.json" > "$W/run.out" 2>&1
python3 -I "$D/check.py" "$W/req.json" wasm && echo RUNCODE_WASM_OK || { echo RUNCODE_WASM_FAIL; tail -n 5 "$W/run.out" | cut -c1-240; }
exit 0
