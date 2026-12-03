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

const encoder = new TextEncoder();
const sse = (...events) => new Response(
  [...events.map((event) => `data: ${JSON.stringify(event)}\n\n`), "data: [DONE]\n\n"].join(""),
  { headers: { "content-type": "text/event-stream" } },
);
const catalog = { object: "list", data: [{ id: "sdk/run-code-model", type: "language", tags: ["tool-use"] }] };
const toolCall = (id, body) => [
  { type: "tool-call", toolCallId: id, toolName: "run_code", input: JSON.stringify({ body }) },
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
    const body = new TextDecoder().decode(init.body);
    state.chatBodies.push(body);
    const call = calls[state.chatBodies.length - 1];
    if (!call) throw new Error(`unexpected gateway request ${state.chatBodies.length}`);
    return sse(...call);
  };
  return { state, fetch };
}

// The page's engine for this proof: the native fx binary runs the body the wasm sends.
// The edge bridge contract is the one src/core/runcode/wasm_js.zig reads: run(requestJson)
// returns the report JSON text (value, error, exit_code, console).
const edge = {
  available: () => 1,
  cancel: () => 0,
  attachVerbs() {},
  async run(requestJson) {
    const request = JSON.parse(requestJson);
    const dir = await mkdtemp(join(tmpdir(), "fx-proof-edge-"));
    const file = join(dir, "body.js");
    await writeFile(file, request.source);
    const { stdout } = await execFileAsync(nativeFx, ["run-code", "--file", file, "--permission-mode", "yolo"], {
      env: { PATH: process.env.PATH, HOME: dir },
    });
    const report = JSON.parse(stdout.trim().split("\n").pop());
    return JSON.stringify({
      value: report.ok ? JSON.stringify(report.value) : null,
      error: report.ok ? null : String(report.error),
      exit_code: report.ok ? 0 : 1,
      console: String(report.console ?? ""),
    });
  },
};

const coreGateway = gateway([toolCall("core-1", "return 1+1;"), text("done")]);
const coreRun = await createFxEngine({
  backend: "wasm",
  wasm: await readFile(coreWasm),
  apiKey: "proof-core-key",
  model: "sdk/run-code-model",
  edge,
  fetch: coreGateway.fetch,
});
const turn = coreRun.prompt("compute with run_code");
const events = [];
for await (const event of turn) events.push(event);
const coreResult = await turn.result;
assert.equal(coreResult.stopReason, "end_turn");
assert.ok(coreGateway.state.chatBodies.length === 2, "the provider saw the run_code result");
assert.ok(coreGateway.state.chatBodies[1].includes('\\"value\\":2') || coreGateway.state.chatBodies[1].includes('"value":2'), "the second request carries value 2");
console.log("PROOF_CORE_RUN_CODE_OK");
await coreRun.close();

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
  onEvent() {},
});
const grid = () => {
  const lines = [];
  const buffer = terminal.buffer.active;
  for (let row = 0; row < buffer.length; row++) lines.push(buffer.getLine(row)?.translateToString(true) ?? "");
  return lines.join("\n");
};
const waitFor = async (predicate, label, ms = 60000) => {
  const deadline = performance.now() + ms;
  while (!predicate()) {
    if (performance.now() >= deadline) throw new Error(`timed out waiting for ${label}:\n${grid()}`);
    await new Promise((resolve) => setTimeout(resolve, 20));
  }
};
await waitFor(() => grid().includes("𝒇x"), "terminal startup", 20000);
runtime.write("compute with run_code\r");
await waitFor(() => termGateway.state.chatBodies.length === 2, "the second provider request");
assert.ok(termGateway.state.chatBodies[1].includes('"value":2') || termGateway.state.chatBodies[1].includes('\\"value\\":2'), "terminal second request carries value 2");
console.log("PROOF_TERM_RUN_CODE_OK");
runtime.abort();
