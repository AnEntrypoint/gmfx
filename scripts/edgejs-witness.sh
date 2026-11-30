#!/bin/sh
cd /workspace/fx/fx || exit 1
P=${EDGE_SPIKE_DIR:-/workspace/tmp/fx/edge}; export P
SRC=${EDGEJS_SRC:-/workspace/tmp/gm/edgejs/src}
BUILD=${EDGEJS_BUILD:?EDGEJS_BUILD names the edgejs cmake build directory}
BASE=${FX_BASE_BIN:?FX_BASE_BIN names the default fx binary to compare against}
fails=0
check() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1 (got $2, want $3)"; fails=$((fails+1)); fi; }
mkdir -p "$P/lib" "$P/js" "$P/prefix"
rm -f "$P/lib"/*
cxx_flags=$(awk '/edge_cli.cc.o:/{f=1;next} f&&/^build/{exit} f' "$BUILD/build.ninja" | sed -n 's/^  DEFINES = //p;s/^  FLAGS = //p;s/^  INCLUDES = //p' | tr '\n' ' ')
[ -n "$cxx_flags" ] || { echo "no edge_cli compile flags in $BUILD/build.ninja"; echo "EDGE_DONE 1"; exit 1; }
eval "g++ -c $cxx_flags native/edgejs/fx_edge.cc -o $P/lib/fx_edge.o" || { echo "shim compile failed"; echo "EDGE_DONE 1"; exit 1; }
find "$BUILD" -name '*.a' -exec ln -sf {} "$P/lib/" \;
ln -sf "$(g++ -print-file-name=libstdc++.so)" "$P/lib/libstdc++.so"
echo "LIBS $(ls "$P/lib" | wc -l)"
timeout 2400 zig build install -Dcpu=baseline -Doptimize=ReleaseSafe -Dupdate-channel=stable -Dedgejs="$P/lib" --prefix "$P/prefix" --cache-dir "$P/cache" > "$P/build.out" 2>&1 & c=$!; echo "CHILD edge_build pid=$c"; wait $c; rc=$?
echo "RC edge_build = $rc"; grep -a 'error' "$P/build.out" | head -8 | cut -c1-220
[ $rc -eq 0 ] || { echo "EDGE_DONE 1"; exit 1; }
FX=$P/prefix/bin/fx
echo "SIZE before=$(stat -c %s "$BASE") after=$(stat -c %s "$FX")"
printf '%s\n' "console.log(fxHost.call('fs_write', JSON.stringify({ path: '$P/js/verb.txt', base64: 'd3JpdHRlbg==' })))" > "$P/js/verb.mjs"
printf '%s\n' "try { const m = await import('node:child_process'); const r = m.spawnSync('true'); console.log('spawn ran ' + r.status) } catch (e) { console.log('refused: ' + e.message) }" > "$P/js/spawn.mjs"
printf '%s\n' "try { const m = await import('node:fs'); m.writeFileSync('$P/js/fs.txt', 'node'); console.log('fs wrote') } catch (e) { console.log(e.message) }" > "$P/js/fs.mjs"
run() { timeout 120 "$FX" run-code --file "$1" --permission-mode "$2" 2>&1 | tail -1; }
check "verb fs_write refused by the Zig gate in ask" "$(run "$P/js/verb.mjs" ask | grep -o EFX_PERMISSION_DENIED)" EFX_PERMISSION_DENIED
check "red: the same verb is admitted in yolo" "$(run "$P/js/verb.mjs" yolo | grep -o '"ok":true')" '"ok":true'
check "allowlist: a spawn in ask is refused at the call by the permission gate" "$(run "$P/js/spawn.mjs" ask | grep -o tool_permission_denied)" tool_permission_denied
check "red: a spawn in yolo runs" "$(run "$P/js/spawn.mjs" yolo | grep -o 'spawn ran 0')" 'spawn ran 0'
check "routing: a node:fs write in ask is refused by the write tool, so writes go through the gated verb" "$(run "$P/js/fs.mjs" ask | grep -o tool_permission_denied)" tool_permission_denied
check "red: node:fs writes in yolo" "$(run "$P/js/fs.mjs" yolo | grep -o 'fs wrote')" 'fs wrote'
printf '%s\n' "const fs = require('node:fs'); console.log('cjs fs ' + typeof fs.readFileSync)" > "$P/js/cjs-fs.js"
check "cjs: require of node:fs works in a run-code body (the host loads before the body)" "$(run "$P/js/cjs-fs.js" yolo | grep -o 'cjs fs function')" 'cjs fs function'
for case_file in native/edgejs/patch-cases/*.js; do
  n=$(basename "$case_file")
  mkdir -p "$P/patchroot/$n/apps/cli/src"
  cp "$case_file" "$P/patchroot/$n/apps/cli/src/bin.js"
  out=$("$FX" freddie --permission-mode yolo --js-root "$P/patchroot/$n" demo 2>&1); rc=$?
  if [ $rc -eq 0 ] && ! printf '%s\n' "$out" | grep -q '^FAIL '; then got=pass; else got=fail; fi
  check "patch case $n (freddie entry, real edge builtins)" "$got" pass
  if [ "$got" = fail ]; then printf 'CAUSE patch case %s rc=%s\n' "$n" "$rc"; printf '%s\n' "$out" | tail -n 8 | cut -c1-300; fi
done
FRED_OUT=$("$FX" freddie --js-root native/edgejs/freddie-root demo a b 2>&1)
check "freddie: fx: specifier resolves in a js-root graph" "$(printf '%s' "$FRED_OUT" | grep -o 'FRED_HOST object')" 'FRED_HOST object'
check "freddie: relative import in the js-root graph" "$(printf '%s' "$FRED_OUT" | grep -o 'FRED_LABEL ok')" 'FRED_LABEL ok'
check "freddie: profile and arguments reach process.argv" "$(printf '%s' "$FRED_OUT" | grep -o 'FRED_ARGV \["demo","a","b"\]')" 'FRED_ARGV ["demo","a","b"]'
NB_OUT=$("$FX" freddie --js-root native/edgejs/freddie-repro/node-builtin-import demo 2>&1)
check "freddie: node: built-ins as the first imports of an entry (freddie's repro)" "$(printf '%s' "$NB_OUT" | grep -o 'NODE_BUILTINS function object')" 'NODE_BUILTINS function object'
DL_OUT=$("$FX" freddie --js-root native/edgejs/freddie-repro/deadline demo 2>&1)
check "freddie entry: a host call at module load runs with no body deadline (freddie's deadline repro)" "$(printf '%s' "$DL_OUT" | grep -c 'READ true')" 1
check "freddie entry: the host call is not refused as past a deadline" "$(printf '%s' "$DL_OUT" | grep -c 'passed its JavaScript deadline')" 0
if [ -f /workspace/freddie/apps/cli/src/bin.js ]; then
  DC_OUT=$("$FX" freddie --js-root /workspace/freddie headless --dump-config 2>&1)
  check "freddie headless --dump-config runs past its process.argv host call" "$(printf '%s' "$DC_OUT" | grep -c 'passed its JavaScript deadline')" 0
fi
PA_OUT=$("$FX" freddie --js-root native/edgejs/freddie-repro/process-module demo a 2>&1)
check "freddie: the process_info argv carries the profile and arguments" "$(printf '%s' "$PA_OUT" | grep -o 'PROCESS_ARGV \["demo","a"\]')" 'PROCESS_ARGV ["demo","a"]'
MC_OUT=$(sh scripts/midcall-check.sh "$FX" "$P/midcall" 2>&1)
check "thebird repro: a stream cut mid tool call ends the turn within six attempts, naming the cause" "$(printf '%s\n' "$MC_OUT" | tail -1)" 'MIDCALL_DONE 0'
ST_OUT=$("$FX" freddie --js-root native/edgejs/freddie-repro/fs-stat-export demo 2>&1)
check "freddie repro: fx:host/fs exports stat" "$(printf '%s' "$ST_OUT" | grep -c 'STAT function')" 1
PE_OUT=$("$FX" freddie --js-root native/edgejs/freddie-repro/process-exit demo 2>&1); PE_RC=$?
PE_GOT=fail
if [ $PE_RC -eq 0 ] && printf '%s' "$PE_OUT" | grep -q 'BEFORE_EXIT' && ! printf '%s' "$PE_OUT" | grep -q 'NOT_REACHED'; then PE_GOT=pass; fi
check "freddie repro: process.exit ends the process after its output" "$PE_GOT" pass
if [ -f /workspace/freddie/apps/cli/test/fx-dumps.js ]; then
  for FW in fx-dumps fx-headless-turn fx-web-serves; do
    FW_OUT=$(FX_BIN="$FX" timeout 600 node /workspace/freddie/apps/cli/test/$FW.js 2>&1); FW_RC=$?
    FW_GOT=fail
    if [ $FW_RC -eq 0 ]; then FW_GOT=pass; fi
    check "freddie witness $FW (node absent from PATH)" "$FW_GOT" pass
    if [ "$FW_GOT" = fail ]; then printf 'CAUSE %s rc=%s\n' "$FW" "$FW_RC"; printf '%s\n' "$FW_OUT" | tail -n 8 | cut -c1-300; fi
  done
fi
ZS_OUT=$("$FX" freddie --permission-mode yolo --js-root native/edgejs/freddie-repro/zstd-fsync demo 2>&1)
check "freddie repro: zstd round trip through edge's libedge_zstd" "$(printf '%s' "$ZS_OUT" | grep -c 'ZSTD_RT true')" 1
check "freddie repro: file handle sync() reaches fs_sync" "$(printf '%s' "$ZS_OUT" | grep -c 'FSYNC_OK')" 1
RV_OUT=$("$FX" freddie --permission-mode yolo --js-root native/edgejs/freddie-repro/resolve demo 2>&1)
check "freddie repro: createRequire(...).resolve finds a package under node_modules" "$(printf '%s' "$RV_OUT" | grep -c 'RESOLVED .*node_modules/tinylib/index.js')" 1
"$FX" freddie --permission-mode yolo --js-root native/edgejs/freddie-repro/inotify demo > "$P/inotify.out" 2>&1 &
IPID=$!
sleep 2
INO=$(ls -l /proc/$IPID/fd 2>/dev/null | grep -c inotify)
wait $IPID
check "freddie repro: 20 watches on one directory hold one inotify instance (fds counted while held)" "$INO" 1
LB_OUT=$("$FX" freddie --permission-mode yolo --js-root native/edgejs/freddie-repro/loopback-refused demo 2>&1)
check "loopback: a model-chosen loopback fetch is refused" "$(printf '%s' "$LB_OUT" | grep -c 'FETCH_REFUSED')" 1
check "loopback: a model-chosen loopback fetch never reaches the target" "$(printf '%s' "$LB_OUT" | grep -c 'FETCH_OK')" 0
WR_OUT=$("$FX" run-code --file native/edgejs/freddie-repro/watch-root/watch.mjs --permission-mode yolo 2>&1)
check "watch: a path under /tmp arms" "$(printf '%s' "$WR_OUT" | grep -c 'tmp ok')" 1
check "watch: a path whose parents do not exist fails instead of arming an ancestor" "$(printf '%s' "$WR_OUT" | grep -c 'missing parents missing err')" 1
check "watch: / is refused" "$(printf '%s' "$WR_OUT" | grep -c 'root refused')" 1
echo "SAFE_MODE not tested: it runs edgejs under Wasmer, and this native quickjs build has EDGE_QUICKJS_WEBASSEMBLY off"
echo "EDGE_DONE $fails"
