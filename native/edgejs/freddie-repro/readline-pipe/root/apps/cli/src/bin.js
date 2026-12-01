import readline from 'node:readline'
const lines = []
const rl = readline.createInterface({ input: process.stdin })
rl.on('line', (line) => lines.push(line))
rl.on('close', () => console.log('READLINE_LINES ' + JSON.stringify(lines)))
