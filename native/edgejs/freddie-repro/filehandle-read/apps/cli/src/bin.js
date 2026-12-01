import { promises as fsp, writeFileSync } from 'node:fs'
const path = '/tmp/fx-filehandle-read.txt'
writeFileSync(path, 'line-one\nline-two\n')
const handle = await fsp.open(path, 'r')
const first = await handle.read(new Uint8Array(4), 0, 4, 0)
const rest = await handle.read({ buffer: new Uint8Array(64), position: 5 })
await handle.close()
const text = (result) => JSON.stringify(new TextDecoder().decode(result.buffer.subarray(0, result.bytesRead)))
console.log('FH_READ ' + first.bytesRead + ' ' + text(first) + ' ' + rest.bytesRead + ' ' + text(rest))
