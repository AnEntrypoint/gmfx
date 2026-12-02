import { createRequire } from "node:module";
import { readFile, writeFile } from "node:fs/promises";
const require = createRequire("/workspace/fx/fx/sdk/node/index.js");
const { Terminal } = require("@xterm/headless");
const { createFxTerminal, supportsJspi, xtermAdapter } = await import("/workspace/fx/fx/sdk/node.js");
const wasmPath = process.argv[2];
const outPath = process.argv[3];
if (!supportsJspi()) throw new Error("JSPI is required");
const terminal = new Terminal({ cols: 120, rows: 40, allowProposedApi: true, scrollback: 2000 });
let output = "";
const decoder = new TextDecoder();
const adapter = xtermAdapter(terminal);
const host = {
  write(bytes) { output += decoder.decode(bytes, { stream: true }); adapter.write(bytes); },
  onData(callback) { return adapter.onData(callback); },
  onResize(callback) { return adapter.onResize(callback); },
  get cols() { return adapter.cols; },
  get rows() { return adapter.rows; },
};
const flush = () => new Promise((resolve) => terminal.write("", resolve));
const wait = async (predicate, label, timeoutMs = 90000) => {
  const deadline = performance.now() + timeoutMs;
  while (!predicate()) {
    await flush();
    if (performance.now() >= deadline) throw new Error("timed out waiting for " + label);
    await new Promise((r) => setTimeout(r, 20));
  }
};
const encoder = new TextEncoder();
const bodies = [];
const fetchStub = async (_url, init) => {
  bodies.push(new TextDecoder().decode(init.body));
  const events = [
    { type: "text-delta", id: "c1", delta: "CAPTURED" },
    { type: "finish", finishReason: { unified: "stop", raw: "stop" }, usage: { inputTokens: { total: 1 }, outputTokens: { total: 1 } } },
  ];
  const text = events.map((event) => "data: " + JSON.stringify(event) + "\n\n").join("") + "data: [DONE]\n\n";
  return new Response(text, { status: 200, headers: { "content-type": "text/event-stream" } });
};
const runtime = await createFxTerminal({
  backend: "wasm",
  wasm: await readFile(wasmPath),
  terminal: host,
  env: { AI_GATEWAY_API_KEY: "runcode-wasm-key" },
  fetch: fetchStub,
});
await runtime.interactive;
await wait(() => output.includes("Run /help for commands"), "startup");
runtime.write("what tools do you have\r");
await wait(() => bodies.length >= 1, "provider request");
await writeFile(outPath, bodies[0]);
console.log("WASM_REQUEST_WRITTEN " + outPath);
runtime.write("/exit\r");
process.exit(0);
