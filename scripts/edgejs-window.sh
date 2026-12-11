#!/bin/sh
cd /workspace/fx/fx || exit 1
G=${1:?group: prefix, freddie, patch, inotify, loopback, finish or runcode}
P=${EDGE_SPIKE_DIR:?EDGE_SPIKE_DIR names the spike directory}; export P
BUILD=${EDGEJS_BUILD:?EDGEJS_BUILD names the edgejs cmake build directory}
BASE=${FX_BASE_BIN:-/workspace/fx/fx/zig-out/bin/gm}
ZIG_DIR=${ZIG_DIR:-/workspace/tmp/fx/zig/zig-toolchain/zig-x86_64-linux-0.17.0}
PATH=/data/cache/node/current/bin:$ZIG_DIR:$PATH; export PATH
FX=$P/prefix/bin/fx
fails=0
check() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1 (got $2, want $3)"; fails=$((fails+1)); fi; }
checkc() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1 (got $2, want $3)"; echo "CAUSE $1:"; printf '%s\n' "$4" | tail -n 8 | cut -c1-300; fails=$((fails+1)); fi; }
run() { timeout 120 "$FX" run-code --file "$1" --permission-mode "$2" 2>&1 | tail -1; }
mkdir -p "$P/lib" "$P/js" "$P/prefix"

if [ "$G" = prefix ]; then
  rm -f "$P/lib"/*
  cxx_flags=$(awk '/edge_cli.cc.o:/{f=1;next} f&&/^build/{exit} f' "$BUILD/build.ninja" | sed -n 's/^  DEFINES = //p;s/^  FLAGS = //p;s/^  INCLUDES = //p' | tr '\n' ' ')
  [ -n "$cxx_flags" ] || { echo "no edge_cli compile flags in $BUILD/build.ninja"; echo "GROUP prefix 1"; exit 1; }
  eval "g++ -c $cxx_flags native/edgejs/fx_edge.cc -o $P/lib/fx_edge.o" || { echo "shim compile failed"; echo "GROUP prefix 1"; exit 1; }
  find "$BUILD" -name '*.a' -exec ln -sf {} "$P/lib/" \;
  ln -sf "$(g++ -print-file-name=libstdc++.so)" "$P/lib/libstdc++.so"
  timeout 2400 zig build install -Dcpu=baseline -Doptimize=ReleaseSafe -Dupdate-channel=stable -Dedgejs="$P/lib" --prefix "$P/prefix" --cache-dir "$P/cache" > "$P/build.out" 2>&1
  rc=$?
  echo "PREFIX_RC $rc"
  [ $rc -eq 0 ] || { grep -a error "$P/build.out" | head -8 | cut -c1-220; echo "GROUP prefix 1"; exit 1; }
  echo "GROUP prefix 0"
  exit 0
fi

[ -x "$FX" ] || { echo "no prefix at $FX: run the prefix group first"; echo "GROUP $G 1"; exit 1; }
printf '%s\n' "console.log(fxHost.call('fs_write', JSON.stringify({ path: '$P/js/verb.txt', base64: 'd3JpdHRlbg==' })))" > "$P/js/verb.mjs"
printf '%s\n' "try { const m = await import('node:child_process'); const r = m.spawnSync('true'); console.log('spawn ran ' + r.status) } catch (e) { console.log('refused: ' + e.message) }" > "$P/js/spawn.mjs"
printf '%s\n' "try { const m = await import('node:fs'); m.writeFileSync('$P/js/fs.txt', 'node'); console.log('fs wrote') } catch (e) { console.log(e.message) }" > "$P/js/fs.mjs"
printf '%s\n' "const fs = require('node:fs'); console.log('cjs fs ' + typeof fs.readFileSync)" > "$P/js/cjs-fs.js"

if [ "$G" = patch ]; then
  check "verb fs_write refused by the Zig gate in ask" "$(run "$P/js/verb.mjs" ask | grep -o EFX_PERMISSION_DENIED)" EFX_PERMISSION_DENIED
  check "red: the same verb is admitted in yolo" "$(run "$P/js/verb.mjs" yolo | grep -o '"ok":true')" '"ok":true'
  check "allowlist: a spawn in ask is refused at the call by the permission gate" "$(run "$P/js/spawn.mjs" ask | grep -o tool_permission_denied)" tool_permission_denied
  check "red: a spawn in yolo runs" "$(run "$P/js/spawn.mjs" yolo | grep -o 'spawn ran 0')" 'spawn ran 0'
  check "routing: a node:fs write in ask is refused by the write tool" "$(run "$P/js/fs.mjs" ask | grep -o tool_permission_denied)" tool_permission_denied
  check "red: node:fs writes in yolo" "$(run "$P/js/fs.mjs" yolo | grep -o 'fs wrote')" 'fs wrote'
  check "cjs: require of node:fs works in a run-code body" "$(run "$P/js/cjs-fs.js" yolo | grep -o 'cjs fs function')" 'cjs fs function'
  "$FX" run-code --file native/edgejs/freddie-repro/exit-code/body.mjs --permission-mode yolo > "$P/exit-code.out" 2>&1
  EC_RC=$?
  checkc "run-code: process.exitCode set by a body becomes the exit code" "$EC_RC" 3 "rc=$EC_RC $(cat "$P/exit-code.out" | tail -n 3)"
  for case_file in native/edgejs/patch-cases/*.js; do
    n=$(basename "$case_file")
    mkdir -p "$P/patchroot/$n/apps/cli/src"
    cp "$case_file" "$P/patchroot/$n/apps/cli/src/bin.js"
    out=$("$FX" freddie --permission-mode yolo --js-root "$P/patchroot/$n" demo 2>&1); rc=$?
    if [ $rc -eq 0 ] && ! printf '%s\n' "$out" | grep -q '^FAIL '; then got=pass; else got=fail; fi
    checkc "patch case $n (freddie entry, real edge builtins)" "$got" pass "rc=$rc
$out"
  done
  echo "GROUP patch $fails"; exit 0
fi

if [ "$G" = freddie ]; then
  FRED_OUT=$("$FX" freddie --js-root native/edgejs/freddie-root demo a b 2>&1)
  checkc "freddie: fx: specifier resolves in a js-root graph" "$(printf '%s' "$FRED_OUT" | grep -o 'FRED_HOST object')" 'FRED_HOST object' "$FRED_OUT"
  checkc "freddie: relative import in the js-root graph" "$(printf '%s' "$FRED_OUT" | grep -o 'FRED_LABEL ok')" 'FRED_LABEL ok' "$FRED_OUT"
  checkc "freddie: profile and arguments reach process.argv" "$(printf '%s' "$FRED_OUT" | grep -o 'FRED_ARGV \["demo","a","b"\]')" 'FRED_ARGV ["demo","a","b"]' "$FRED_OUT"
  NB_OUT=$("$FX" freddie --js-root native/edgejs/freddie-repro/node-builtin-import demo 2>&1)
  checkc "freddie: node: built-ins as the first imports of an entry" "$(printf '%s' "$NB_OUT" | grep -o 'NODE_BUILTINS function object')" 'NODE_BUILTINS function object' "$NB_OUT"
  DL_OUT=$("$FX" freddie --js-root native/edgejs/freddie-repro/deadline demo 2>&1)
  checkc "freddie entry: a host call at module load runs with no body deadline" "$(printf '%s' "$DL_OUT" | grep -c 'READ true')" 1 "$DL_OUT"
  checkc "freddie entry: the host call is not refused as past a deadline" "$(printf '%s' "$DL_OUT" | grep -c 'passed its JavaScript deadline')" 0 "$DL_OUT"
  DC_OUT=$("$FX" freddie --js-root /workspace/freddie headless --dump-config 2>&1)
  checkc "freddie headless --dump-config runs past its process.argv host call" "$(printf '%s' "$DC_OUT" | grep -c 'passed its JavaScript deadline')" 0 "$DC_OUT"
  PA_OUT=$("$FX" freddie --js-root native/edgejs/freddie-repro/process-module demo a 2>&1)
  checkc "freddie: the process_info argv carries the profile and arguments" "$(printf '%s' "$PA_OUT" | grep -o 'PROCESS_ARGV \["demo","a"\]')" 'PROCESS_ARGV ["demo","a"]' "$PA_OUT"
  ST_OUT=$("$FX" freddie --js-root native/edgejs/freddie-repro/fs-stat-export demo 2>&1)
  checkc "freddie repro: fx:host/fs exports stat" "$(printf '%s' "$ST_OUT" | grep -c 'STAT function')" 1 "$ST_OUT"
  PE_OUT=$("$FX" freddie --js-root native/edgejs/freddie-repro/process-exit demo 2>&1); PE_RC=$?
  PE_GOT=fail
  if [ $PE_RC -eq 0 ] && printf '%s' "$PE_OUT" | grep -q 'BEFORE_EXIT' && ! printf '%s' "$PE_OUT" | grep -q 'NOT_REACHED'; then PE_GOT=pass; fi
  checkc "freddie repro: process.exit ends the process after its output" "$PE_GOT" pass "rc=$PE_RC
$PE_OUT"
  for FW in fx-dumps fx-headless-turn fx-web-serves; do
    FW_OUT=$(FX_BIN="$FX" timeout 600 node /workspace/freddie/apps/cli/test/$FW.js 2>&1); FW_RC=$?
    FW_GOT=fail
    if [ $FW_RC -eq 0 ]; then FW_GOT=pass; fi
    checkc "freddie witness $FW" "$FW_GOT" pass "rc=$FW_RC
$FW_OUT"
  done
  ZS_OUT=$("$FX" freddie --permission-mode yolo --js-root native/edgejs/freddie-repro/zstd-fsync demo 2>&1)
  checkc "freddie repro: zstd round trip through edge's libedge_zstd" "$(printf '%s' "$ZS_OUT" | grep -c 'ZSTD_RT true')" 1 "$ZS_OUT"
  checkc "freddie repro: file handle sync() reaches fs_sync" "$(printf '%s' "$ZS_OUT" | grep -c 'FSYNC_OK')" 1 "$ZS_OUT"
  RV_OUT=$("$FX" freddie --permission-mode yolo --js-root native/edgejs/freddie-repro/resolve demo 2>&1)
  checkc "freddie repro: createRequire(...).resolve finds a package under node_modules" "$(printf '%s' "$RV_OUT" | grep -c 'RESOLVED .*node_modules/tinylib/index.js')" 1 "$RV_OUT"
  WR_OUT=$("$FX" run-code --file native/edgejs/freddie-repro/watch-root/watch.mjs --permission-mode yolo 2>&1)
  checkc "watch: a path under /tmp arms" "$(printf '%s' "$WR_OUT" | grep -c 'tmp ok')" 1 "$WR_OUT"
  checkc "watch: a path whose parents do not exist fails instead of arming an ancestor" "$(printf '%s' "$WR_OUT" | grep -c 'missing parents missing err')" 1 "$WR_OUT"
  checkc "watch: / is refused" "$(printf '%s' "$WR_OUT" | grep -c 'root refused')" 1 "$WR_OUT"
  echo "GROUP freddie $fails"; exit 0
fi

if [ "$G" = inotify ]; then
  "$FX" freddie --permission-mode yolo --js-root native/edgejs/freddie-repro/inotify-base demo > "$P/inotify-base.out" 2>&1 &
  BPID=$!
  sleep 2
  BASE=$(ls -l /proc/$BPID/fd 2>/dev/null | grep -c inotify)
  wait $BPID
  "$FX" freddie --permission-mode yolo --js-root native/edgejs/freddie-repro/inotify demo > "$P/inotify.out" 2>&1 &
  IPID=$!
  sleep 2
  INO=$(ls -l /proc/$IPID/fd 2>/dev/null | grep -c inotify)
  wait $IPID
  checkc "freddie repro: 20 watches on one directory add one inotify instance over the no-watch baseline" "$((INO - BASE))" 1 "baseline=$BASE with_watches=$INO
$(tail -n 5 "$P/inotify.out")"
  echo "GROUP inotify $fails"; exit 0
fi

if [ "$G" = loopback ]; then
  LB_OUT=$("$FX" freddie --permission-mode yolo --js-root native/edgejs/freddie-repro/loopback-refused demo 2>&1)
  checkc "loopback: a model-chosen loopback fetch is refused" "$(printf '%s' "$LB_OUT" | grep -c 'FETCH_REFUSED')" 1 "$LB_OUT"
  checkc "loopback: a model-chosen loopback fetch never reaches the target" "$(printf '%s' "$LB_OUT" | grep -c 'FETCH_OK')" 0 "$LB_OUT"
  echo "GROUP loopback $fails"; exit 0
fi

if [ "$G" = finish ]; then
  MC_OUT=$(sh scripts/midcall-check.sh "$FX" "$P/midcall" 2>&1)
  checkc "thebird repro: a stream cut mid tool call ends the turn within six attempts" "$(printf '%s\n' "$MC_OUT" | tail -1)" 'MIDCALL_DONE 0' "$MC_OUT"
  zig build test -Dedgejs="$P/lib" -Dtest-area=gateway --cache-dir "$P/testcache-gateway" > "$P/gateway-test.out" 2>&1
  checkc "finish-reason: gateway unit tests (terminal chunks, last finish wins)" "$?" 0 "$(tail -n 12 "$P/gateway-test.out")"
  echo "GROUP finish $fails"; exit 0
fi

if [ "$G" = runcode ]; then
  zig build test -Dedgejs="$P/lib" -Dtest-area=runcode --cache-dir "$P/testcache-runcode" > "$P/runcode-test.out" 2>&1
  checkc "runcode unit tests" "$?" 0 "$(tail -n 20 "$P/runcode-test.out")"
  echo "GROUP runcode $fails"; exit 0
fi
echo "unknown group $G"; echo "GROUP $G 1"; exit 1
