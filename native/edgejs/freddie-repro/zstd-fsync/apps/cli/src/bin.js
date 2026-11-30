import { zstdCompressSync, zstdDecompressSync } from 'node:zlib'
import { open } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
const data = Buffer.from('zstd round trip '.repeat(40))
const back = zstdDecompressSync(zstdCompressSync(data))
console.log('ZSTD_RT ' + (Buffer.from(back).toString() === data.toString()))
const path = join(tmpdir(), 'fx-fsync-' + process.pid + '.txt')
const handle = await open(path, 'w')
await handle.writeFile('synced')
await handle.sync()
await handle.close()
console.log('FSYNC_OK')
