import { spawnSync } from 'node:child_process'
const r = spawnSync('sh', ['-c', 'if [ -c /proc/$$/fd/1 ]; then echo CHARDEV >&2; else readlink /proc/$$/fd/1 >&2; fi; echo out'], { stdio: ['pipe', 'ignore', 'pipe'] })
console.log('I17 ' + JSON.stringify({ status: r.status, err: String(r.stderr ?? '').trim(), error: r.error ? r.error.code ?? r.error.message : null }))
