import { afterEach, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { FX_BIN } from "../evals/eval-helpers";
import { startDynamicFakeGateway, TmuxSession, tmuxAvailable } from "./tmux-helpers";

const PROMPT = "Show the tool rows.";
const roots: string[] = [];
const gateways: Array<{ stop(): void }> = [];
let session: TmuxSession | null = null;

afterEach(async () => {
  if (session) await session.kill();
  session = null;
  for (const gateway of gateways.splice(0)) gateway.stop();
  for (const root of roots.splice(0)) rmSync(root, { recursive: true, force: true });
});

function sse(events: object[]) {
  return new Response(
    events.map((event) => "data: " + JSON.stringify(event) + "\n\n").join("") + "data: [DONE]\n\n",
    { headers: { "content-type": "text/event-stream" } },
  );
}

function finish(reason: string) {
  return { type: "finish", finishReason: { unified: reason, raw: reason } };
}

function runCodeBody(body: string, toolCallId: string) {
  return sse([{ type: "tool-call", toolCallId, toolName: "run_code", input: { body } }, finish("tool-calls")]);
}

function verbCall(verb: string, input: object, toolCallId: string) {
  return sse([
    { type: "tool-call", toolCallId, toolName: "run_code", input: { body: "return await gm." + verb + "(" + JSON.stringify(input) + ");" } },
    finish("tool-calls"),
  ]);
}

function answer(text: string) {
  return sse([{ type: "text-delta", id: "answer_1", delta: text }, finish("stop")]);
}

test.skipIf(!tmuxAvailable())("probe: current tool-call rows", async () => {
  const root = realpathSync(mkdtempSync(join(tmpdir(), "fx-tool-rows-")));
  roots.push(root);
  const home = join(root, "home");
  const workspace = join(root, "workspace");
  mkdirSync(join(home, ".fx"), { recursive: true });
  mkdirSync(workspace, { recursive: true });
  writeFileSync(join(home, ".fx", "settings.json"), JSON.stringify({ sandbox: "none", permission: {} }));
  writeFileSync(join(workspace, "README.md"), "# probe\n");
  const gateway = startDynamicFakeGateway(async (body) => {
    if (body.includes('"toolCallId":"row_read"')) return answer("rows fixture complete");
    if (body.includes('"toolCallId":"row_fail"')) return verbCall("read_file", { path: "README.md" }, "row_read");
    if (body.includes('"toolCallId":"row_ok"')) return runCodeBody('return await gm.run_shell({ command: "ls no-such-entry-here" });', "row_fail");
    if (!body.includes(PROMPT)) return answer("unexpected request");
    return runCodeBody('return await gm.run_shell({ command: "ls -1" });', "row_ok");
  });
  gateways.push(gateway);
  session = await TmuxSession.create({
    cmd: FX_BIN,
    cwd: workspace,
    env: {
      HOME: home,
      AI_GATEWAY_API_KEY: "fake-tool-row-key",
      VERCEL_OIDC_TOKEN: undefined,
      FX_GATEWAY_BASE_URL: gateway.baseUrl,
      FX_GATEWAY_CHAT_URL: gateway.chatUrl,
      FX_MODEL: "openai/gpt-5",
      FX_AUTO_UPGRADE: "0",
      FX_PERMISSION_MODE: "yolo",
      NO_COLOR: "1",
    },
    width: 120,
    height: 40,
  });
  await session.waitForComposer(30_000);
  await session.sendText(PROMPT);
  await session.waitForText("rows fixture complete", 60_000);
  const screen = await session.captureFullScrollback();
  expect(screen).toContain("Ran ls -1: exit 0 · README.md");
  expect(screen).toMatch(/Exited [1-9]\d* ls no-such-entry-here: ls: cannot access 'no-such-entry-here': No such file or directory/);
  expect(screen).toContain("Read README.md: # probe");
}, 120_000);
