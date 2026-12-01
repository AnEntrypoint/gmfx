import * as nodeProcess from 'node:process'
const chunks = []
process.stdin.on('data', (chunk) => chunks.push(String(chunk)))
process.stdin.on('end', () => {
  process.stdout.write('STDIN[' + chunks.join('') + ']')
  process.stdout.write('|RAW_DONE')
  console.log('|TYPES ' + typeof process.stdin + ' ' + typeof nodeProcess.stdin + ' ' + typeof nodeProcess.stdout.write)
})
