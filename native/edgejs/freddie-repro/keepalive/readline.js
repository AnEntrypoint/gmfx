const readline = require('node:readline')
const rl = readline.createInterface({ input: process.stdin })
rl.on('line', (line) => { console.log('RL_LINE ' + line) })
rl.on('close', () => { console.log('RL_CLOSE') })
return 'R'
