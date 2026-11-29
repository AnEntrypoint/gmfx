import assert from "node:assert/strict";
import test from "node:test";
import { readFile } from "node:fs/promises";
import { createFxEngine, supportsJspi } from "../node.js";

const wasmPath = process.env.FX_CORE_WASM;
assert.ok(wasmPath, "FX_CORE_WASM names the fx-core build");
assert.ok(supportsJspi(), "the wasm runtime needs JSPI (node --experimental-wasm-jspi)");
const wasm = await readFile(wasmPath);
const chatUrl = "https://models.example/v1/chat/completions";
const provider = { name: "local", baseUrl: "https://models.example/v1/", models: { "local-model": { contextWindow: 32768, maxOutputTokens: 4096, supportsToolUse: true } } };
const encoder = new TextEncoder();
const frame = (chunk) => "data: " + JSON.stringify(chunk) + "\n\n";
const toolStart = { choices: [{ index: 0, delta: { role: "assistant", tool_calls: [{ index: 0, id: "call-1", type: "function", function: { name: "lookup", arguments: "" } }] }, finish_reason: null }] };
const argsA = { choices: [{ index: 0, delta: { tool_calls: [{ index: 0, function: { arguments: '{"key":' } }] }, finish_reason: null }] };
const argsB = { choices: [{ index: 0, delta: { tool_calls: [{ index: 0, function: { arguments: '"alpha"}' } }] }, finish_reason: null }] };
const finishTools = { choices: [{ index: 0, delta: {}, finish_reason: "tool_calls" }] };
const finishStop = { choices: [{ index: 0, delta: {}, finish_reason: "stop" }] };
const answer = { id: "chat-1", model: "local-model", choices: [{ index: 0, delta: { role: "assistant", content: "alpha is beta" }, finish_reason: null }] };
const toolTurn = frame(toolStart) + frame(argsA) + frame(argsB) + frame(finishTools);
const answerTurn = frame(answer) + frame(finishStop);

function bodyStream(text, { size, delayMs }) {
  const bytes = encoder.encode(text);
  let offset = 0;
  return new ReadableStream({
    async pull(controller) {
      if (offset >= bytes.length) return controller.close();
      await new Promise((done) => setTimeout(done, delayMs));
      controller.enqueue(bytes.slice(offset, offset + size));
      offset += size;
    },
  });
}

async function runStreams(turns, { size = 7, delayMs = 3 } = {}) {
  const requests = [];
  let executed = 0;
  const fetch = async (input, init = {}) => {
    const url = String(input?.url ?? input);
    if (url !== chatUrl) return new Response("unexpected " + url, { status: 599 });
    const turn = turns[requests.length];
    requests.push(url);
    if (turn === undefined) return new Response("", { status: 500 });
    return new Response(bodyStream(turn, { size, delayMs }), { status: 200, headers: { "content-type": "text/event-stream" } });
  };
  const lookup = {
    name: "lookup",
    description: "Looks up a key",
    idempotent: true,
    inputSchema: { type: "object", properties: { key: { type: "string" } }, required: ["key"] },
    execute: async () => { executed += 1; return "value of alpha is beta"; },
  };
  const engine = await createFxEngine({ backend: "wasm", wasm, provider, model: "local-model", fetch, credentials: () => ({ apiKey: "sk-test" }), tools: [lookup] });
  try {
    const turn = engine.prompt("look up alpha");
    let text = "";
    let streamError = null;
    try {
      for await (const event of turn) if (event.type === "text_delta") text += event.delta;
    } catch (error) {
      streamError = String(error?.message ?? error);
    }
    const result = streamError !== null ? { error: streamError } : await turn.result.then((value) => ({ stopReason: value.stopReason }), (error) => ({ error: String(error?.message ?? error) }));
    return { text, result, executed, requests: requests.length };
  } finally {
    await engine.close();
  }
}

test("a streamed tool call split across reads runs and the turn completes", async () => {
  const outcome = await runStreams([toolTurn + "data: [DONE]\n\n", answerTurn + "data: [DONE]\n\n"]);
  assert.equal(outcome.result.stopReason, "end_turn");
  assert.equal(outcome.text, "alpha is beta");
  assert.equal(outcome.executed, 1);
  assert.equal(outcome.requests, 2);
});

test("a tool call split across slow reads (past the host poll window) still runs", async () => {
  const outcome = await runStreams([toolTurn + "data: [DONE]\n\n", answerTurn + "data: [DONE]\n\n"], { size: 40, delayMs: 60 });
  assert.equal(outcome.result.stopReason, "end_turn");
  assert.equal(outcome.executed, 1);
});

test("a stream cut mid tool call is incomplete and the tool does not run", async () => {
  const outcome = await runStreams([frame(toolStart) + frame(argsA)]);
  assert.match(outcome.result.error ?? "", /incomplete|IncompleteStream/i);
  assert.equal(outcome.executed, 0);
  assert.equal(outcome.requests, 1);
});

test("a stream that ends after finish_reason without [DONE] is complete", async () => {
  const outcome = await runStreams([toolTurn, answerTurn]);
  assert.equal(outcome.result.stopReason, "end_turn", JSON.stringify(outcome.result));
  assert.equal(outcome.text, "alpha is beta");
  assert.equal(outcome.executed, 1);
  assert.equal(outcome.requests, 2);
});

test("a CRLF framed stream with [DONE] runs the tool", async () => {
  const crlf = (text) => text.replace(/\n\n/g, "\r\n\r\n");
  const outcome = await runStreams([crlf(toolTurn + "data: [DONE]\n\n"), crlf(answerTurn + "data: [DONE]\n\n")]);
  assert.equal(outcome.result.stopReason, "end_turn");
  assert.equal(outcome.executed, 1);
});
