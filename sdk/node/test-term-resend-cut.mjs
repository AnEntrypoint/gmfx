#!/usr/bin/env node
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { createFxEngine, supportsJspi } from "../node.js";

const scriptDir = fileURLToPath(new URL(".", import.meta.url));
const wasmPath = resolve(process.argv[2] || resolve(scriptDir, "../../zig-out/bin/fx-core.wasm"));
if (!supportsJspi()) process.exit(2);
const wasm = await readFile(wasmPath);
const encoded = new TextEncoder();
const decoded = new TextDecoder();

const partialLine = 'data: {"type":"text-delta","id":"answer_1","delta":"partial answer"}\n\n';
const failureLines = [
  'data: {"type":"error","error":{"code":"invalid_request_error","message":"bad input"}}\n\n',
  'data: {"type":"finish","finishReason":{"unified":"error","raw":"provider_error"}}\n\n',
  "data: [DONE]\n\n",
];
const answerLines = [
  'data: {"type":"text-delta","id":"answer_2","delta":"Second answer."}\n\n',
  'data: {"type":"finish","finishReason":{"unified":"stop","raw":"stop"}}\n\n',
  "data: [DONE]\n\n",
];
function streamOf(lines, { close }) {
  return new Response(new ReadableStream({
    start(controller) {
      for (const line of lines) controller.enqueue(encoded.encode(line));
      if (close) controller.close();
    },
  }), { status: 200, headers: { "content-type": "text/event-stream" } });
}
function bodyText(init) {
  const raw = init?.body;
  if (typeof raw === "string") return raw;
  if (raw instanceof Uint8Array || raw instanceof ArrayBuffer) return decoded.decode(raw);
  return String(raw ?? "");
}
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const timeout = (label, ms = 15000) => new Promise((_, reject) => setTimeout(() => reject(new Error(`timed out waiting for ${label}`)), ms));

const scenarios = [
  { name: "cancel-partial", responses: [{ lines: [partialLine], close: false }], cancel: true, needles: ["first prompt", "partial answer", "second prompt"] },
  { name: "cancel-no-partial", responses: [{ lines: [], close: false }], cancel: true, needles: ["first prompt", "second prompt"] },
  { name: "failed-no-partial", responses: [{ lines: failureLines, close: true }], cancel: false, needles: ["first prompt", "second prompt"] },
];

async function run(scenario) {
  const bodies = [];
  const queue = [...scenario.responses, { lines: answerLines, close: true }];
  let firstStarted;
  const firstFetch = new Promise((resolve) => { firstStarted = resolve; });
  const fetch = async (url, init) => {
    if (String(url).endsWith("/coding-agent/v1/models")) return new Response("{}", { status: 404 });
    bodies.push(bodyText(init));
    if (bodies.length === 1) firstStarted();
    const next = queue.shift() ?? { lines: answerLines, close: true };
    return streamOf(next.lines, next);
  };
  const agent = await Promise.race([
    createFxEngine({ backend: "wasm", wasm, fetch, apiKey: "resend-cut-key", modelCatalog: [{ id: "xai/grok-4.7" }], model: "xai/grok-4.7" }),
    timeout("engine initialize"),
  ]);
  try {
    const controller = new AbortController();
    const first = agent.prompt("first prompt", { signal: controller.signal });
    await Promise.race([firstFetch, timeout("first request")]);
    await sleep(500);
    if (scenario.cancel) controller.abort();
    const firstResult = await Promise.race([first.result, timeout("first turn result")]).catch((error) => {
      if (scenario.cancel) throw error;
      return { stopReason: "error", error };
    });
    if (scenario.cancel && firstResult.stopReason !== "cancelled") {
      throw new Error(`first turn stopped as ${firstResult.stopReason}, not cancelled`);
    }
    if (!scenario.cancel && bodies.length !== 1) throw new Error(`non-retryable failure was retried: ${bodies.length} requests before the resend`);
    const second = agent.prompt("second prompt");
    await Promise.race([second.result, timeout("second turn result")]);
    if (bodies.length < 2) throw new Error("no resend request was made");
    const resend = bodies[1];
    const missing = scenario.needles.filter((needle) => !resend.includes(needle));
    if (missing.length > 0) throw new Error(`resend body lacks ${missing.join(", ")}`);
  } finally {
    await agent.close();
  }
}

const results = [];
for (const scenario of scenarios) {
  try {
    await run(scenario);
    results.push(`${scenario.name}: pass`);
  } catch (error) {
    results.push(`${scenario.name}: FAIL ${error.message}`);
  }
}
console.log(results.join("\n"));
if (results.some((line) => line.includes("FAIL"))) process.exit(1);
