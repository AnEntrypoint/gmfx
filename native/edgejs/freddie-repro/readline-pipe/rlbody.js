const readline = require('node:readline')
const lines = []
const rl = readline.createInterface({ input: process.stdin })
rl.on('line', (line) => lines.push(line))
await new Promise((resolve) => rl.once('close', resolve))
return lines
