#!/usr/bin/env node
import { strict as assert } from "node:assert";
import { execFile } from "node:child_process";
import { mkdtemp, readFile, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { promisify } from "node:util";
import xtermHeadless from "@xterm/headless";
import { createFxEngine, createFxTerminal, supportsJspi, xtermAdapter } from "../node.js";

const { Terminal } = xtermHeadless;
const execFileAsync = promisify(execFile);
const coreWasm = resolve(process.env.FX_PROOF_CORE_WASM ?? "");
const termWasm = resolve(process.env.FX_PROOF_TERM_WASM ?? "");
const nativeFx = resolve(process.env.FX_PROOF_FX ?? "");
if (!supportsJspi()) throw new Error("run with --experimental-wasm-jspi");

const sse = (...events) => new Response(
  [...events.map((event) => `data: ${JSON.stringify(event)}\n\n`), "data: [DONE]\n\n"].join(""),
  { headers: { "content-type": "text/event-stream" } },
);
const catalog = { object: "list", data: [{ id: "sdk/run-code-model", type: "language", tags: ["tool-use"] }] };
const toolCall = (id, body) => [
  { type: "tool-call", toolCallId: id, toolName: "run_code", input: { body } },
  { type: "finish", finishReason: { unified: "tool-calls", raw: "tool-calls" } },
];
const text = (delta) => [
  { type: "text-delta", id: "answer", delta },
  { type: "finish", finishReason: { unified: "stop", raw: "stop" } },
];

function gateway(calls) {
  const state = { chatBodies: [] };
  const fetch = async (url, init = {}) => {
    if (String(init.method ?? "GET").toUpperCase() === "GET") return Response.json(catalog);
    state.chatBodies.push(new TextDecoder().decode(init.body ?? new Uint8Array()));
    const call = calls[Math.min(state.chatBodies.length, calls.length) - 1];
    return sse(...call);
  };
  return { state, fetch };
}

// The page's engine for this proof is the native fx binary. The wasm sends the body as a
// function expression (request.source); the bridge runs it and reports its value through a marker.
const edge = {
  available: () => 1,
  cancel: () => 0,
  attachVerbs() {},
  async run(requestJson) {
    const request = JSON.parse(requestJson);
    const dir = await mkdtemp(join(tmpdir(), "fx-proof-edge-"));
    const file = join(dir, "run.cjs");
    const script = [
      "const __cp = require('node:child_process');",
      "globalThis.fxHost = {",
      "  denyNodeIo: " + JSON.stringify(request.denyNodeIo) + ",",
      "  root: " + JSON.stringify(request.root) + ",",
      "  sourceName: " + JSON.stringify(request.sourceName) + ",",
      "  isModule: false,",
      "  mainEntry: false,",
      "  budgetMs: " + JSON.stringify(request.budgetMs ?? 0) + ",",
      "  bootstrap: " + JSON.stringify(request.bootstrap) + ",",
      "  verbs: " + JSON.stringify(request.verbs) + ",",
      "  source: " + JSON.stringify(request.source) + ",",
      "  sink: (text) => process.stdout.write(String(text) + '\\n'),",
      "  resolve: () => '!module resolution is not available in the proof bridge',",
      "  embedded: () => undefined,",
      "  finish: (value, error, code) => {",
      "    if (error) process.stdout.write('__PROOF_ERROR__' + String(error) + '\\n');",
      "    else process.stdout.write('__PROOF_VALUE__' + String(value) + '\\n');",
      "  },",
      "  call: (name, argsJson) => {",
      "    if (name === 'fx.resolve') return '!module resolution is not available in the proof bridge';",
      "    if (name !== 'shell') return JSON.stringify({ ok: false, error: 'verb ' + name + ' is not available in the proof bridge' });",
      "    const args = JSON.parse(argsJson);",
      "    const child = __cp.spawnSync('/bin/sh', ['-c', String(args.command)], { cwd: " + JSON.stringify(dir) + ", encoding: 'utf8' });",
      "    return JSON.stringify({ ok: true, text: JSON.stringify({ exit_code: child.status ?? 1, output_delta: String(child.stdout ?? '') + String(child.stderr ?? '') }) });",
      "  },",
      "};",
      request.prelude,
    ].join("\n");
    await writeFile(file, script);
    let stdout = "";
    try {
      ({ stdout } = await execFileAsync(process.execPath, [file], { cwd: dir, env: { PATH: process.env.PATH, HOME: dir } }));
    } catch (error) {
      stdout = String(error.stdout ?? "");
    }
    const lines = stdout.split("\n");
    const value = lines.find((item) => item.startsWith("__PROOF_VALUE__"));
    const failure = lines.find((item) => item.startsWith("__PROOF_ERROR__"));
    return JSON.stringify({
      value: value ? value.slice("__PROOF_VALUE__".length) : null,
      error: failure ? failure.slice("__PROOF_ERROR__".length) : null,
      exit_code: failure ? 1 : 0,
      console: stdout,
    });
  },
};

const workspace = {
  info: { version: 1, root: "/ws", cwd: "/ws", home: "/home/fx", gitAvailable: false, ephemeral: true },
  permission: "allow-sandboxed",
  exec: async () => ({ exitCode: 0, stdout: "", stderr: "" }),
};

function toolNames(body) {
  return (JSON.parse(body).tools ?? []).map((tool) => tool.name);
}

function assertRunCodeValue(body, label) {
  const at = body.indexOf("tool-result");
  assert.ok(at >= 0, label + ": the provider saw a tool result");
  const result = body.slice(at, at + 400);
  assert.ok(/value\\*":2/.test(result), label + ": run_code returned value 2: " + result);
}

const verbCommand = "printf gm-%s verb-ok";
const coreGateway = gateway([toolCall("core-1", `return await gm.shell({ action: "run", command: "${verbCommand}" });`), text("done")]);
const core = await createFxEngine({
  backend: "wasm",
  wasm: await readFile(coreWasm),
  apiKey: "proof-core-key",
  model: "sdk/run-code-model",
  edge,
  fetch: coreGateway.fetch,
});
const turn = core.prompt("compute with run_code");
for await (const event of turn) void event;
assert.equal((await turn.result).stopReason, "end_turn");
assert.equal(coreGateway.state.chatBodies.length, 2);
const coreToolResult = coreGateway.state.chatBodies[1];
assert.ok(coreToolResult.includes("gm-verb-ok") && !coreGateway.state.chatBodies[0].includes("gm-verb-ok"), "core: a gm.run_shell verb ran inside run_code and its output reached the model");
console.log("VERB_OUTPUT_IN_TOOL_RESULT", JSON.stringify(coreToolResult.slice(coreToolResult.indexOf("output_delta"), coreToolResult.indexOf("output_delta") + 40)));
assert.deepEqual(toolNames(coreGateway.state.chatBodies[0]), ["run_code"], "core: the provider request lists one tool, run_code");
console.log("PROOF_CORE_RUN_CODE_OK");
await core.close();

const terminal = new Terminal({ cols: 96, rows: 30, allowProposedApi: true });
const termGateway = gateway([toolCall("term-1", "return 1+1;"), text("done")]);
const config = new Map([["model", "sdk/run-code-model"], ["mode", "auto"]]);
const runtime = await createFxTerminal({
  backend: "wasm",
  wasm: await readFile(termWasm),
  terminal: xtermAdapter(terminal),
  configStore: { get: (id) => config.get(id) ?? null, set: (id, value) => config.set(id, value) },
  env: { AI_GATEWAY_API_KEY: "proof-term-key" },
  fetch: termGateway.fetch,
  edge,
  workspace,
  onEvent() {},
});
const grid = () => {
  const lines = [];
  const buffer = terminal.buffer.active;
  for (let row = 0; row < buffer.length; row++) lines.push(buffer.getLine(row)?.translateToString(true) ?? "");
  return lines.join("\n");
};
const waitFor = async (predicate, label, ms) => {
  const deadline = performance.now() + ms;
  while (!predicate()) {
    if (performance.now() >= deadline) throw new Error(`timed out waiting for ${label}:\n${grid()}`);
    await new Promise((resolve) => setTimeout(resolve, 20));
  }
};
await waitFor(() => grid().includes("gm"), "terminal startup", 30000);
runtime.write("compute with run_code\r");
await waitFor(() => termGateway.state.chatBodies.length === 2, "the second provider request", 60000);
assertRunCodeValue(termGateway.state.chatBodies[1], "terminal");
assert.deepEqual(toolNames(termGateway.state.chatBodies[0]), ["run_code"], "terminal: the provider request lists one tool, run_code");
console.log("PROOF_TERM_RUN_CODE_OK");
runtime.abort();
