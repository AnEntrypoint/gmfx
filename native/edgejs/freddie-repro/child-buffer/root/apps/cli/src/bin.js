const cp = require('child_process')
const child = cp.spawn('sh', ['-c', 'printf "hi\\n"'], { stdio: ['ignore', 'pipe', 'inherit'] })
child.stdout.on('data', chunk => {
  console.log('type=' + Object.prototype.toString.call(chunk) + ' isBuffer=' + Buffer.isBuffer(chunk))
  console.log('chunk.indexOf("\\\\n")=' + chunk.indexOf('\n') + ' Buffer.from(chunk).indexOf("\\\\n")=' + Buffer.from(chunk).indexOf('\n'))
})
child.on('close', code => console.log('close ' + code))
