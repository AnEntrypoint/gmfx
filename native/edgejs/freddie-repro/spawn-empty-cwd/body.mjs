import { spawnSync } from 'node:child_process'
const r = spawnSync('pwd', [], { cwd: '' })
console.log('CWD_RESULT ' + JSON.stringify({ status: r.status, out: String(r.stdout ?? '').trim(), err: r.error ? r.error.code ?? r.error.message : null }))
