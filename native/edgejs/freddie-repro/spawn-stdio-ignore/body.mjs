import { spawnSync } from 'node:child_process'
const r = spawnSync('sh', ['-c', 'readlink /proc/self/fd/1 >&2; echo out'], { stdio: ['pipe', 'ignore', 'pipe'] })
console.log('I17 ' + JSON.stringify({ status: r.status, err: String(r.stderr ?? '').trim(), error: r.error ? r.error.code ?? r.error.message : null }))
