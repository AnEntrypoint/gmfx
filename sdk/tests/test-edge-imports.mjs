import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { edgeImports } from "../wasm-runtime.js";

const shim = { Suspending: function (fn) { return fn; }, promising: (fn) => fn };
const encoder = new TextEncoder();
const decoder = new TextDecoder();

function instanceWith(exports = {}) {
  return { exports: { memory: new WebAssembly.Memory({ initial: 4 }), ...exports } };
}

function put(instance, ptr, value) {
  const bytes = encoder.encode(value);
  new Uint8Array(instance.exports.memory.buffer, ptr, bytes.length).set(bytes);
  return bytes.length;
}

function read(instance, ptr, length) {
  return decoder.decode(new Uint8Array(instance.exports.memory.buffer, ptr, length));
}

function bumpAllocator(instance) {
  let next = 1024;
  const freed = [];
  return {
    freed,
    fx_verb_alloc(size) { const ptr = next; next += size; return ptr; },
    fx_verb_free(ptr, size) { freed.push([ptr, size]); },
  };
}

test("without an engine the imports report unavailable and refuse runs", async () => {
  const instance = instanceWith();
  const { imports } = edgeImports(undefined, () => instance, shim);
  assert.equal(imports.fx_js_available(), 0);
  assert.equal(await imports.fx_js_run(0, 0, 0, 0, 0), -1);
  assert.equal(imports.fx_js_cancel(0, 0), -1);
});

test("a report that fits is written to the output and its length returned", async () => {
  const instance = instanceWith();
  const seen = [];
  const edge = {
    available: () => true,
    run: async (request) => { seen.push(request); return JSON.stringify({ value: "1", error: null, exit_code: 0, console: "" }); },
  };
  const { imports } = edgeImports(edge, () => instance, shim);
  const request = '{"runId":"r1","handle":3}';
  const reqLen = put(instance, 0, request);
  const length = await imports.fx_js_run(0, reqLen, 512, 1024, 900);
  assert.equal(imports.fx_js_available(), 1);
  assert.deepEqual(seen, [request]);
  assert.equal(JSON.parse(read(instance, 512, length)).exit_code, 0);
});

test("a cancelled run returns -2", async () => {
  const instance = instanceWith();
  const { imports } = edgeImports({ run: async () => null }, () => instance, shim);
  assert.equal(await imports.fx_js_run(0, put(instance, 0, "{}"), 512, 1024, 900), -2);
});

test("an oversized report is kept for the chunked read pair and released", async () => {
  const instance = instanceWith();
  const report = JSON.stringify({ value: "x".repeat(5000), error: null, exit_code: 0, console: "" });
  const { imports } = edgeImports({ run: async () => report }, () => instance, shim);
  const length = await imports.fx_js_run(0, put(instance, 0, "{}"), 512, 16, 900);
  assert.equal(length, report.length);
  let collected = "";
  for (let offset = 0; offset < length;) {
    const count = imports.fx_js_result_read(offset, 2048, 1000);
    assert.ok(count > 0);
    collected += read(instance, 2048, count);
    offset += count;
  }
  assert.equal(collected, report);
  imports.fx_js_result_release();
  assert.equal(imports.fx_js_result_read(0, 2048, 10), -1);
});

test("an engine that throws reports engine failure in status bit 0", async () => {
  const instance = instanceWith();
  const { imports } = edgeImports({ run: async () => { throw new Error("no environment"); } }, () => instance, shim);
  const status = 900;
  const length = await imports.fx_js_run(0, put(instance, 0, "{}"), 512, 1024, status);
  assert.ok(length > 0);
  assert.equal(new Uint8Array(instance.exports.memory.buffer)[status] & 1, 1);
  assert.match(JSON.parse(read(instance, 512, length)).error, /no environment/);
});

test("a cancel goes to the engine and reports its status", () => {
  const instance = instanceWith();
  const cancelled = [];
  const { imports } = edgeImports({ cancel: (runId) => { cancelled.push(runId); return 0; } }, () => instance, shim);
  const length = put(instance, 0, "run-7");
  assert.equal(imports.fx_js_cancel(0, length), 0);
  assert.deepEqual(cancelled, ["run-7"]);
});

test("attach hands the engine a verb handler that calls fx_verb_call", async () => {
  const allocator = bumpAllocator();
  let pending = null;
  const instance = instanceWith({
    ...allocator,
    fx_verb_call(handle, namePtr, nameLen, argsPtr, argsLen, outPtr, outCap) {
      const reply = JSON.stringify({ handle, name: read(instance, namePtr, nameLen), args: read(instance, argsPtr, argsLen) });
      const bytes = encoder.encode(reply);
      if (bytes.length <= outCap) {
        new Uint8Array(instance.exports.memory.buffer, outPtr, bytes.length).set(bytes);
        return bytes.length;
      }
      pending = bytes;
      return bytes.length;
    },
    fx_verb_reply_read(offset, ptr, cap) {
      const chunk = pending.subarray(offset, offset + cap);
      new Uint8Array(instance.exports.memory.buffer, ptr, chunk.length).set(chunk);
      return chunk.length;
    },
    fx_verb_reply_release() { pending = null; },
  });
  let handler = null;
  const { attach } = edgeImports({ attachVerbs: (fn) => { handler = fn; } }, () => instance, shim);
  attach();
  assert.equal(typeof handler, "function");
  assert.equal(await handler(7, "fs_read", '{"path":"a"}'), JSON.stringify({ handle: 7, name: "fs_read", args: '{"path":"a"}' }));
  assert.equal(allocator.freed.length, 3);
});

test("a verb reply larger than the buffer is read in chunks", async () => {
  const allocator = bumpAllocator();
  const big = "y".repeat(150000);
  let pending = null;
  const instance = instanceWith({
    ...allocator,
    fx_verb_call(_handle, _n, _nl, _a, _al, _o, _oc) {
      pending = encoder.encode(big);
      return pending.length;
    },
    fx_verb_reply_read(offset, ptr, cap) {
      const chunk = pending.subarray(offset, offset + cap);
      new Uint8Array(instance.exports.memory.buffer, ptr, chunk.length).set(chunk);
      return chunk.length;
    },
    fx_verb_reply_release() { pending = null; },
  });
  let handler = null;
  edgeImports({ attachVerbs: (fn) => { handler = fn; } }, () => instance, shim).attach();
  assert.equal(await handler(1, "fs_read", "{}"), big);
});

test("a fx wasm without a verb allocator rejects verb calls with a named error", async () => {
  const instance = instanceWith();
  let handler = null;
  edgeImports({ attachVerbs: (fn) => { handler = fn; } }, () => instance, shim).attach();
  await assert.rejects(handler(1, "fs_read", "{}"), /no verb allocator/);
});

test("fx-core exports the verb allocator and a verb call reaches fx_verb_call in the real module", async () => {
  const path = process.env.FX_CORE_WASM;
  assert.ok(path, "FX_CORE_WASM names the fx-core build");
  const module = await WebAssembly.compile(await readFile(path));
  let instance = null;
  const group = edgeImports(undefined, () => instance);
  const imports = {};
  for (const { module: moduleName, name, kind } of WebAssembly.Module.imports(module)) {
    assert.equal(kind, "function", `import ${moduleName}.${name} is not a function`);
    imports[moduleName] ??= {};
    imports[moduleName][name] = () => 52;
  }
  Object.assign(imports.fx, group.imports);
  instance = await WebAssembly.instantiate(module, imports);
  const exports = instance.exports;
  assert.equal(typeof exports.fx_verb_alloc, "function");
  assert.equal(typeof exports.fx_verb_free, "function");
  const ptr = exports.fx_verb_alloc(16);
  assert.ok(ptr > 0, "fx_verb_alloc returns a pointer");
  new Uint8Array(exports.memory.buffer, ptr, 16).fill(7);
  exports.fx_verb_free(ptr, 16);
  let handler = null;
  edgeImports({ attachVerbs: (fn) => { handler = fn; } }, () => instance).attach();
  await assert.rejects(handler(4096, "fs_read", "{}"), /fx_verb_call failed with -1/);
});

test("an engine that throws reports its exception text in the run report", async () => {
  const instance = instanceWith();
  const { imports } = edgeImports({ run: async () => { throw new Error("ReferenceError: gm is not defined"); } }, () => instance, shim);
  const length = await imports.fx_js_run(0, put(instance, 0, "{}"), 512, 1024, 900);
  assert.ok(length > 0);
  assert.match(JSON.parse(read(instance, 512, length)).error, /ReferenceError: gm is not defined/);
});
