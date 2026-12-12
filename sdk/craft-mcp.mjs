import { spawn } from 'node:child_process';
import { createInterface } from 'node:readline';
import { existsSync, readdirSync } from 'node:fs';
import { join } from 'node:path';

export const PROTOCOL = '2025-06-18';
const CALL_TIMEOUT_MS = 120000;

export class CraftCliSession {
  constructor(id, binary, { spawnImpl = spawn, timeoutMs = CALL_TIMEOUT_MS } = {}) {
    this.id = id;
    this.binary = binary;
    this.spawnImpl = spawnImpl;
    this.timeoutMs = timeoutMs;
    this.pending = new Map();
    this.nextId = 1;
    this.child = null;
    this.tools = null;
  }

  start() {
    if (this.child) return;
    this.child = this.spawnImpl(this.binary, ['mcp'], { stdio: ['pipe', 'pipe', 'pipe'] });
    const lines = createInterface({ input: this.child.stdout });
    lines.on('line', (line) => this.receive(line));
    this.child.stderr.on('data', () => {});
    this.child.on('exit', () => {
      for (const { reject } of this.pending.values()) reject(new Error(this.id + ': the craft CLI exited'));
      this.pending.clear();
      this.child = null;
      this.tools = null;
    });
  }

  receive(line) {
    let message;
    try {
      message = JSON.parse(line);
    } catch {
      return;
    }
    if (message.id === undefined || !this.pending.has(message.id)) return;
    const { resolve, reject, timer } = this.pending.get(message.id);
    clearTimeout(timer);
    this.pending.delete(message.id);
    if (message.error) reject(new Error(this.id + ': ' + (message.error.message ?? JSON.stringify(message.error))));
    else resolve(message.result);
  }

  request(method, params) {
    this.start();
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new Error(this.id + ': ' + method + ' timed out after ' + this.timeoutMs + ' ms'));
      }, this.timeoutMs);
      this.pending.set(id, { resolve, reject, timer });
      this.child.stdin.write(JSON.stringify({ jsonrpc: '2.0', id, method, params }) + '\n');
    });
  }

  async initialize() {
    await this.request('initialize', { protocolVersion: PROTOCOL, capabilities: {}, clientInfo: { name: 'gmfx-craft-mcp', version: '1' } });
    this.child.stdin.write(JSON.stringify({ jsonrpc: '2.0', method: 'notifications/initialized' }) + '\n');
  }

  async listTools() {
    if (this.tools) return this.tools;
    await this.initialize();
    const result = await this.request('tools/list', {});
    this.tools = result.tools ?? [];
    return this.tools;
  }

  async callTool(name, args) {
    await this.listTools();
    return this.request('tools/call', { name, arguments: args ?? {} });
  }

  close() {
    if (this.child) this.child.kill();
    this.child = null;
    this.tools = null;
  }
}

export class CraftMcpBridge {
  constructor(apps, options = {}) {
    this.sessions = new Map(Object.entries(apps).map(([id, binary]) => [id, new CraftCliSession(id, binary, options)]));
  }

  async listTools() {
    const out = [];
    for (const [id, session] of this.sessions) {
      const tools = await session.listTools();
      for (const tool of tools) out.push({ ...tool, name: id + '.' + tool.name, app: id, upstream: tool.name });
    }
    return out;
  }

  async callTool(qualified, args) {
    const dot = qualified.indexOf('.');
    const id = dot < 0 ? '' : qualified.slice(0, dot);
    const session = this.sessions.get(id);
    if (!session) throw new Error('no craft app named ' + id);
    return session.callTool(qualified.slice(dot + 1), args);
  }

  close() {
    for (const session of this.sessions.values()) session.close();
  }
}

export const CRAFT_BINARY_ROOT = process.env.CRAFT_CLI_ROOT ?? '/workspace/tmp/craft-cli';

const findCli = (dir, id) => {
  const candidates = [join(dir, 'bin', id + '-cli'), join(dir, 'bin', id)];
  return candidates.find((path) => existsSync(path)) ?? null;
};

export const discoverBinaries = (root = CRAFT_BINARY_ROOT) => {
  if (!existsSync(root)) return {};
  const found = {};
  for (const id of readdirSync(root)) {
    const dir = join(root, id);
    if (!existsSync(join(dir, 'DONE'))) continue;
    const bin = findCli(dir, id);
    if (bin) found[id] = bin;
  }
  return found;
};
