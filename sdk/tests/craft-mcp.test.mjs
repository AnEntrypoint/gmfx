import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { CraftMcpBridge } from '../craft-mcp.mjs';

const CADCRAFT = process.env.CADCRAFT_CLI ?? '/workspace/tmp/craft-cli/cadcraft/bin/cadcraft-cli';

test('an app tools are its own tools/list, qualified by the app id', { skip: !existsSync(CADCRAFT) }, async () => {
  const bridge = new CraftMcpBridge({ cadcraft: CADCRAFT }, { timeoutMs: 60000 });
  try {
    const tools = await bridge.listTools();
    assert.ok(tools.length >= 5);
    assert.ok(tools.every((tool) => tool.name.startsWith('cadcraft.')));
    assert.ok(tools.some((tool) => tool.name === 'cadcraft.inspect_drawing'));
  } finally {
    bridge.close();
  }
});

test('one tool call returns the app real output', { skip: !existsSync(CADCRAFT) }, async () => {
  const bridge = new CraftMcpBridge({ cadcraft: CADCRAFT }, { timeoutMs: 60000 });
  try {
    const result = await bridge.callTool('cadcraft.inspect_drawing', {});
    assert.ok(Array.isArray(result.content) && result.content[0].type === 'text');
    assert.match(result.content[0].text, /"entityCount"/);
  } finally {
    bridge.close();
  }
});

test('an unknown app is refused without starting a process', async () => {
  const bridge = new CraftMcpBridge({});
  await assert.rejects(bridge.callTool('nope.tool', {}), /no craft app named nope/);
});
