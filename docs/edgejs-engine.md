# The fx JavaScript engine: edge.js

Status: the only engine. `fx js`, `fx run-code`, `fx freddie` and `fx:host` all run on edge.js, which is Node's library code over N-API on the QuickJS-NG engine. The removal of the earlier engine is recorded in the hyperagent specs. Nothing here makes edge a sandbox.

## What it is

Edge is linked into the fx binary. A build needs `-Dedgejs=<dir>`, where `<dir>` holds edge's static libraries, `libstdc++.so` and the compiled shim. A build without that flag has no JavaScript engine, and `fx freddie` says so.

```
zig build -Dedgejs=<dir> ...
fx run-code --file <script> --permission-mode ask|yolo
```

Files: native/edgejs/fx_edge.cc (the embedding, compiled with g++ because edge's libraries use the libstdc++ ABI), src/core/runcode/edge_run_prelude.js (the prelude: resolve and load hooks, result reporting on beforeExit, the deadline timer), src/core/runcode/runcode_bootstrap.js (the `gm` global and the verb catalog), scripts/edgejs-window.sh (the witness groups).

## Completion

A body's result is reported when the event loop is empty, not when the body returns. Pending timers, child processes and stdin readers finish first, as they do under Node. The deadline timer is unref'd, so it cannot keep the process alive by itself. A body whose promise never settles reports an error when the loop empties.

## The gate is a policy gate, not a sandbox

- Native verbs reach the script as `fxHost.call(name, argsJson)`. They go through the same Zig permission path as `run_code` verbs, so a verb the mode does not admit is refused with EFX_PERMISSION_DENIED.
- Node's own permission binding is not the gate: `--permission` is ignored by edge, `process.permission.has` always returns false and `internalBinding('permission')` is not registered.
- Outside yolo, the prelude refuses the Node I/O modules (child_process, cluster, dgram, dns, fs, fs/promises, http, http2, https, inspector, net, tls, worker_threads) at resolve time, and through `process.getBuiltinModule` and `process.binding`. Work goes through `fxHost.call` verbs instead.
- It is bypassable by anything the prelude does not hook. Open holes: `fetch` and `process.dlopen` stay available outside yolo. Do not describe this engine as a sandbox.
- Safe mode under Wasmer is untested: gm's native QuickJS build has EDGE_QUICKJS_WEBASSEMBLY off.

## Limits

- Edge is the only engine, so a failing edge build fails every JavaScript path, including `fx freddie`.
- The witness groups that check it are the ones in scripts/edgejs-window.sh; a green group is the proof, not this document.
