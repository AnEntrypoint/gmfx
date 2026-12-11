(function (callHost, verbsText, sink, rootDir, mainEntry) {
  const show = (value) => (typeof value === 'string' ? value : typeof value === 'object' && value !== null ? JSON.stringify(value) : String(value));
  const write = (...args) => sink(args.map(show).join(' '));
  if (!mainEntry) globalThis.console = { log: write, info: write, debug: write, warn: write, error: write };
  delete globalThis.alert;
  delete globalThis.confirm;
  delete globalThis.prompt;
  const catalog = JSON.parse(verbsText);
  const rawCall = (name, args) => JSON.parse(callHost(name, JSON.stringify(args ?? {})));
  const fx = {};
  for (const verb of catalog) {
    if (verb.kind === 'host') {
      fx[verb.name] = (args) => rawCall(verb.name, args);
    } else {
      fx[verb.name] = (args) => {
        const reply = rawCall(verb.name, args);
        if (reply.ok === false) throw new Error(reply.error ?? verb.name + ' failed');
        return reply.text;
      };
    }
  }
  const aliases = { run_shell: 'Bash', grep: 'grep_files', find: 'glob_files', fetch: 'FetchURL' };
  for (const [alias, name] of Object.entries(aliases)) if (fx[name]) fx[alias] = fx[name];
  fx.verbs = (args) => {
    if (args && args.names) return catalog.map((verb) => verb.name);
    if (args && args.name !== undefined) {
      const found = catalog.find((verb) => verb.name === args.name);
      if (found === undefined) throw new Error('unknown verb: ' + args.name);
      return found;
    }
    return catalog;
  };
  globalThis.fx = fx;
  let host = null;
  let hostFailure = null;
  const hostReady = import('fx:host').then((loaded) => { host = loaded.default; }, (error) => { hostFailure = error; });
  const loadedHost = () => {
    if (host === null) throw hostFailure ?? new Error('fx:host did not load');
    return host;
  };

  const normalize = (path) => {
    const absolute = path.startsWith('/');
    const parts = [];
    for (const part of path.split('/')) {
      if (part === '' || part === '.') continue;
      if (part === '..') parts.pop();
      else parts.push(part);
    }
    return (absolute ? '/' : '') + parts.join('/');
  };
  const dirOf = (path) => {
    const index = path.lastIndexOf('/');
    return index <= 0 ? '/' : path.slice(0, index);
  };
  const readText = (path) => {
    const reply = rawCall('fx.read_text', { path });
    return reply.ok ? reply.text : null;
  };
  const resolveFile = (base) => {
    const candidates = [base, base + '.js', base + '.cjs', base + '.json', base + '/index.js', base + '/index.cjs', base + '/index.json'];
    return candidates.find((candidate) => readText(candidate) !== null) ?? null;
  };
  const moduleCache = new Map();
  const locatedErrors = new WeakSet();
  const functionHeaderLines = 2;
  const sourceLine = (error) => {
    const frame = /(?:<input>|<anonymous>):(\d+)/.exec(String(error.stack ?? ''));
    const line = frame === null ? 0 : Number(frame[1]) - functionHeaderLines;
    return line > 0 ? ':' + line : '';
  };
  const locate = (thrown, path, hasLines) => {
    const error = thrown !== null && typeof thrown === 'object' ? thrown : new Error(String(thrown));
    if (locatedErrors.has(error)) return error;
    const original = error.message;
    error.message = path + (hasLines ? sourceLine(error) : '') + ': ' + original;
    if (typeof error.stack === 'string' && original !== '') error.stack = error.stack.replace(original, error.message);
    locatedErrors.add(error);
    return error;
  };
  const loadFile = (path) => {
    const cached = moduleCache.get(path);
    if (cached) return cached.exports;
    const text = readText(path);
    const module = { exports: {}, id: path, filename: path };
    moduleCache.set(path, module);
    const isJson = path.endsWith('.json');
    const dir = dirOf(path);
    try {
      if (isJson) module.exports = JSON.parse(text);
      else new Function('exports', 'require', 'module', '__filename', '__dirname', text).call(module.exports, module.exports, makeRequire(dir), module, path, dir);
    } catch (thrown) {
      moduleCache.delete(path);
      throw locate(thrown, path, !isJson);
    }
    return module.exports;
  };
  const makeRequire = (dir) => (spec) => {
    if (spec === 'fx') return fx;
    if (spec.startsWith('fx/')) {
      const verb = fx[spec.slice(3)];
      if (verb === undefined) throw new Error("Cannot find verb '" + spec.slice(3) + "'");
      return verb;
    }
    if (spec === 'fx:host') return loadedHost();
    if (spec.startsWith('tjs:')) {
      throw new Error("'" + spec + "' is not available in run_code; use fx.read_file, fx.write_file, fx.fs_read or fx.run_shell");
    }
    if (spec.startsWith('./') || spec.startsWith('../') || spec.startsWith('/')) {
      const target = spec.startsWith('/') ? spec : dir + '/' + spec;
      const resolved = resolveFile(normalize(target));
      if (resolved === null) throw new Error("Cannot find module '" + spec + "' from '" + dir + "'");
      return loadFile(resolved);
    }
    const resolved = callHost('fx.resolve', 'require\n' + dir + '/(require)\n' + spec);
    if (typeof resolved !== 'string') throw new Error("Cannot find module '" + spec + "': the host returned no resolution");
    if (resolved.startsWith('!')) throw new Error(resolved.slice(1));
    if (resolved.startsWith('fx:host/')) return loadedHost().modules[resolved.slice('fx:host/'.length)];
    if (resolved.startsWith('freddie:')) throw new Error("'" + spec + "' is an ES module; use import instead of require");
    return loadFile(resolved);
  };
  const require = makeRequire(rootDir);
  const commonJs = (path, text) => {
    if (path.endsWith('.cjs')) return true;
    if (!path.endsWith('.js') || /^\s*(import|export)\s/m.test(text)) return false;
    return /\bmodule\.exports\b|\bexports\.[A-Za-z_$]/.test(text);
  };
  const exportName = /^[A-Za-z_$][A-Za-z0-9_$]*$/;
  globalThis.__fxCjsLoaded = (path) => loadFile(path);
  globalThis.__fxCjsWrap = (path, text) => {
    if (path.endsWith('.json')) return 'export default ' + JSON.stringify(JSON.parse(text)) + '\n';
    if (!commonJs(path, text)) return null;
    const exported = loadFile(path);
    const lines = ['const __fxCjs = globalThis.__fxCjsLoaded(' + JSON.stringify(path) + ')', 'export default __fxCjs'];
    if (exported !== null && (typeof exported === 'object' || typeof exported === 'function')) {
      Object.keys(exported).forEach((name, index) => {
        if (name === 'default' || !exportName.test(name)) return;
        lines.push('const __fxN' + index + ' = __fxCjs[' + JSON.stringify(name) + ']', 'export { __fxN' + index + ' as ' + name + ' }');
      });
    }
    return lines.join('\n') + '\n';
  };
  return [fx, require, hostReady];
})
