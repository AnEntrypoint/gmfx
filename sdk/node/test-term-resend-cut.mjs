#!/usr/bin/env node
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import xtermHeadless from "@xterm/headless";
import { createFxTerminal, supportsJspi, xtermAdapter } from "../node.js";

const { Terminal } = xtermHeadless;
const scriptDir = fileURLToPath(new URL(".", import.meta.url));
const wasmPath = resolve(process.argv[2] || resolve(scriptDir, "../../zig-out/bin/fx-term.wasm"));
if (!supportsJspi()) process.exit(2);
const wasm = await readFile(wasmPath);
const encoded = new TextEncoder();

function sse(lines) {
  return new Response(new ReadableStream({
    start(controller) {
      for (const line of lines) controller.enqueue(encoded.encode(line));
      controller.close();
    },
  }), { status: 200, headers: { "content-type": "text/event-stream" } });
}
const partialThenFailure = () => sse([
  'data: {"type":"text-delta","id":"answer_1","delta":"partial answer"}\n\n',
  'data: {"type":"error","error":{"code":"invalid_request_error","message":"bad input"}}\n\n',
  'data: {"type":"finish","finishReason":{"unified":"error","raw":"invalid_request_error"}}\n\n',
  "data: [DONE]\n\n",
]);
const failureOnly = () => sse([
  'data: {"type":"error","error":{"code":"invalid_request_error","message":"bad input"}}\n\n',
  'data: {"type":"finish","finishReason":{"unified":"error","raw":"invalid_request_error"}}\n\n',
  "data: [DONE]\n\n",
]);
const answered = () => sse([
  'data: {"type":"text-delta","id":"answer_2","delta":"Second answer."}\n\n',
  'data: {"type":"finish","finishReason":{"unified":"stop","raw":"stop"}}\n\n',
  "data: [DONE]\n\n",
]);

function grid(terminal) {
  const lines = [];
  for (let row = 0; row < terminal.buffer.active.length; row++) {
    lines.push(terminal.buffer.active.getLine(row)?.translateToString(true) ?? "");
  }
  return lines.join("\n");
}
async function waitFor(predicate, label, terminal) {
  const deadline = performance.now() + 20000;
  while (!predicate()) {
    await new Promise((resolve) => terminal.write("", resolve));
    if (performance.now() >= deadline) throw new Error(`timed out waiting for ${label}:\n${grid(terminal)}`);
    await new Promise((resolve) => setTimeout(resolve, 20));
  }
}

async function scenario(name, first) {
  const bodies = [];
  const responses = [first, answered];
  const fetch = async (_url, init) => {
    const raw = init?.body;
    bodies.push(typeof raw === "string" ? raw : raw instanceof Uint8Array || raw instanceof ArrayBuffer ? new TextDecoder().decode(raw) : String(raw ?? ""));
    const next = responses.shift();
    if (!next) return new Response("unexpected request", { status: 500 });
    return next();
  };
  const terminal = new Terminal({ cols: 120, rows: 40, allowProposedApi: true, scrollback: 1000 });
  const runtime = await createFxTerminal({
    backend: "wasm",
    wasm,
    terminal: xtermAdapter(terminal),
    env: { AI_GATEWAY_API_KEY: "term-resend-cut-key" },
    fetch,
  });
  try {
    await waitFor(() => grid(terminal).includes("Run /help for commands"), "startup", terminal);
    runtime.write("first prompt\r");
    await waitFor(() => bodies.length >= 1, "first request", terminal);
    await new Promise((resolve) => setTimeout(resolve, 3000));
    runtime.write("second prompt\r");
    await waitFor(() => bodies.length >= 2, "resend request", terminal);
    await new Promise((resolve) => setTimeout(resolve, 500));
    const resend = bodies[1];
    for (const needle of ["first prompt", "second prompt"]) {
      if (!resend.includes(needle)) throw new Error(`${name}: resend body lacks ${needle}`);
    }
    if (name === "partial" && !resend.includes("partial answer")) {
      throw new Error(`${name}: resend body lacks the cut turn's partial`);
    }
  } finally {
    runtime.write("/exit\r");
    await Promise.race([runtime.exited.catch(() => {}), new Promise((resolve) => setTimeout(resolve, 5000))]);
  }
  return name;
}

const done = [];
done.push(await scenario("partial", partialThenFailure));
done.push(await scenario("no-partial", failureOnly));
console.log(`resend after cut turn passed: ${done.join(", ")}`);
