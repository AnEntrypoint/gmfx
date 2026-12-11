const fx = globalThis.fxHost
const realFs = require('node:fs')
globalThis.__fxNativeFetch = globalThis.fetch
const nodeModule = require('node:module')
const { pathToFileURL } = require('node:url')
const realExit = process.exit.bind(process)
const nodeIo = ['child_process', 'cluster', 'dgram', 'dns', 'fs', 'fs/promises', 'http', 'http2', 'https', 'inspector', 'net', 'tls', 'worker_threads']
const refusedIo = new Set(fx.denyNodeIo ? nodeIo : [])
const isRefusedIo = (specifier) => refusedIo.has(String(specifier).replace(/^node:/, ''))
const refusal = (specifier) => new Error("'" + specifier + "' is refused by the fx permission gate; use the fx verbs")
if (fx.denyNodeIo) {
  const getBuiltinModule = process.getBuiltinModule
  process.getBuiltinModule = function (specifier) {
    if (isRefusedIo(specifier)) throw refusal(specifier)
    return getBuiltinModule.call(process, specifier)
  }
  process.binding = function (specifier) {
    throw refusal(specifier)
  }
}
let finished = false
const finish = (value, error, code) => {
  if (finished) return
  finished = true
  fx.finish(value, error, code)
}
const callHost = (name, args) => fx.call(name, args)
const errorText = (reason) => (reason !== null && typeof reason === 'object' && typeof reason.stack === 'string' && reason.stack !== '' ? reason.stack : String(reason))
const sourceName = typeof fx.sourceName === 'string' && fx.sourceName !== '' ? fx.sourceName : '<body>'
const bodyUrl = pathToFileURL(sourceName.startsWith('/') ? sourceName : fx.root + '/' + sourceName.replace(/[<>]/g, '_') + '.mjs').href
const isVirtual = (specifier) => specifier.startsWith('fx:host') || specifier.startsWith('freddie:') || specifier.startsWith('tjs:')
const isPath = (specifier) => specifier.startsWith('/') || specifier.startsWith('./') || specifier.startsWith('../')
nodeModule.registerHooks({
  resolve(specifier, context, nextResolve) {
    if (specifier === bodyUrl && fx.isModule) return { url: bodyUrl, format: 'module', shortCircuit: true }
    if (isVirtual(specifier)) return { url: specifier, format: 'module', shortCircuit: true }
    if (nodeModule.isBuiltin(specifier) && !nodeIo.includes(String(specifier).replace(/^node:/, ''))) return nextResolve(specifier, context)
    if (isPath(specifier) && context.parentURL !== undefined && context.parentURL.startsWith('freddie:')) {
      const base = context.parentURL.slice('freddie:'.length)
      const dir = base.slice(0, base.lastIndexOf('/'))
      const parts = (specifier.startsWith('/') ? specifier : '/' + dir + '/' + specifier).split('/')
      const out = []
      for (const part of parts) {
        if (part === '' || part === '.') continue
        if (part === '..') out.pop()
        else out.push(part)
      }
      return { url: 'freddie:' + out.join('/'), format: 'module', shortCircuit: true }
    }
    if (isPath(specifier) || /^[a-z][a-z0-9+.-]*:/i.test(specifier) && !specifier.startsWith('node:')) return nextResolve(specifier, context)
    const parent = context.parentURL === undefined ? fx.root + '/<body>' : context.parentURL.startsWith('file://') ? decodeURIComponent(new URL(context.parentURL).pathname) : context.parentURL
    const reply = callHost('fx.resolve', 'import\n' + parent + '\n' + specifier)
    if (typeof reply !== 'string') throw new ReferenceError('the host returned no resolution for ' + specifier + ' (' + typeof reply + ')')
    if (reply.startsWith('!')) throw new ReferenceError(reply.slice(1))
    if (isVirtual(reply)) return { url: reply, format: 'module', shortCircuit: true }
    let resolved = reply
    try { resolved = realFs.realpathSync(reply) } catch (error) { resolved = reply }
    return { url: pathToFileURL(resolved).href, shortCircuit: true }
  },
  load(url, context, nextLoad) {
    if (url === bodyUrl && fx.isModule) return { format: 'module', source: fx.source, shortCircuit: true }
    if (isVirtual(url)) {
      const text = fx.embedded(url)
      if (text === undefined) throw new Error('no such module: ' + url)
      return { format: 'module', source: text, shortCircuit: true }
    }
    return nextLoad(url, context)
  },
})
const bootstrap = (0, eval)(fx.bootstrap)
const [ns, requireFx, hostReady] = bootstrap(callHost, fx.verbs, (text) => fx.sink(text), fx.root, fx.mainEntry)
if (!fx.mainEntry) process.on('exit', (code) => {
  if (finished) return
  finish(undefined, code === 0 ? undefined : 'process.exit(' + code + ')', code & 255)
})
const run = async () => {
  await hostReady
  const fn = fx.isModule ? (await import(bodyUrl)).default : (0, eval)(fx.source)
  if (typeof fn !== 'function') throw new Error('the body does not load')
  const result = await fn(ns, requireFx, undefined)
  const text = JSON.stringify(result)
  completion = { text: text === undefined ? 'null' : text, code: process.exitCode === undefined ? -1 : Number(process.exitCode) & 255 }
}
let completion = null
if (!fx.mainEntry) process.on('beforeExit', () => {
  if (completion !== null) finish(completion.text, undefined, completion.code)
  else finish(undefined, 'the body did not complete before the event loop emptied', -1)
})
if (!fx.mainEntry && fx.budgetMs > 0) {
  const deadline = setTimeout(() => {
    finish(undefined, 'the body passed its JavaScript deadline of ' + fx.budgetMs + ' ms', -1)
    realExit(1)
  }, fx.budgetMs)
  if (typeof deadline.unref === 'function') deadline.unref()
}
if (!fx.mainEntry) run().then(() => {}, (reason) => {
  finish(undefined, errorText(reason), -1)
  realExit(1)
})
