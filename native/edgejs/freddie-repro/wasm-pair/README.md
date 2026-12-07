# wasm pair witness (queue item 0)

Built from e6060a8f5 with `zig build fx-core-wasm -Dwasm-surface=core` and `zig build fx-term-wasm -Dwasm-surface=term -Dremote-terminal=true`.

Both files import `fx_js_available`, `fx_js_run`, `fx_js_result_read` and `fx_js_result_release` (checked with `WebAssembly.Module.imports`).

Witness: `node sdk/node/test-browser-edge-run-code.mjs` with `FX_PROOF_CORE_WASM`, `FX_PROOF_TERM_WASM` and `FX_PROOF_FX` set to the pair and the native fx. It prints `PROOF_CORE_RUN_CODE_OK` and `PROOF_TERM_RUN_CODE_OK`, and the `gm.shell` output `gm-verb-ok` reaches the provider in the tool result.

The pair, the proof log and `SHA256SUMS` are in `/workspace/tmp/fx/wasm-pair/e6060a8f5/`.
