import { createInterface } from 'node:readline';
import { CraftMcpBridge, discoverBinaries, PROTOCOL } from './craft-mcp.mjs';

export const serveCraftMcp = ({ apps = discoverBinaries(), input = process.stdin, output = process.stdout, bridge = new CraftMcpBridge(apps) } = {}) => {
  const send = (message) => output.write(JSON.stringify(message) + '\n');
  const reply = (id, result) => send({ jsonrpc: '2.0', id, result });
  const fail = (id, code, message) => send({ jsonrpc: '2.0', id, error: { code, message } });

  const handle = async (message) => {
    if (message.id === undefined) return;
    const { id, method, params = {} } = message;
    try {
      if (method === 'initialize') return reply(id, { protocolVersion: PROTOCOL, capabilities: { tools: { listChanged: false } }, serverInfo: { name: 'gmfx-craft', version: '1' }, instructions: 'Craft apps: each tool is <app>.<tool>, taken from that app\'s own tools/list over its <app>-cli mcp server.' });
      if (method === 'ping') return reply(id, {});
      if (method === 'tools/list') return reply(id, { tools: await bridge.listTools() });
      if (method === 'tools/call') {
        try {
          const result = await bridge.callTool(params.name, params.arguments ?? {});
          return reply(id, result);
        } catch (error) {
          return reply(id, { content: [{ type: 'text', text: String(error.message ?? error) }], isError: true });
        }
      }
      return fail(id, -32601, 'method not found: ' + method);
    } catch (error) {
      return fail(id, -32603, String(error.message ?? error));
    }
  };

  const lines = createInterface({ input });
  const pending = [];
  lines.on('line', (line) => {
    let message;
    try {
      message = JSON.parse(line);
    } catch {
      return;
    }
    pending.push(handle(message));
  });
  lines.on('close', async () => {
    await Promise.all(pending);
    bridge.close();
  });
  return bridge;
};

if (process.argv[1] && import.meta.url === new URL('file://' + process.argv[1]).href) serveCraftMcp();
