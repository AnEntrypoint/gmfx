const cp = require('child_process')
const child = cp.spawn('cat', [], { stdio: ['pipe', 'pipe', 'pipe'] })
let out = ''
child.stdout.on('data', (d) => { out += String(d) })
child.stdin.write('hello-pipe\n')
child.stdin.end()
child.on('close', (code) => { console.log('SPAWN_CLOSE code=' + code + ' out=' + JSON.stringify(out)) })
return 'S'
