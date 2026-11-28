const zlib = require('node:zlib')
const joined = Buffer.concat([zlib.zstdCompressSync(Buffer.from('first-frame;')), zlib.zstdCompressSync(Buffer.from('second-frame;')), zlib.zstdCompressSync(Buffer.from('third-frame;'))])
const wanted = 'first-frame;second-frame;third-frame;'
let failed = false
const expect = (label, actual) => {
  const ok = actual === wanted
  if (!ok) failed = true
  console.log(`${ok ? 'PASS' : 'FAIL'} ${label}: ${JSON.stringify(actual)}${ok ? '' : ` (wanted ${JSON.stringify(wanted)})`}`)
}
expect('zstdDecompressSync of three concatenated frames', zlib.zstdDecompressSync(joined).toString())
zlib.zstdDecompress(joined, (error, out) => {
  expect('zstdDecompress (callback) of three concatenated frames', error ? String(error.message) : out.toString())
  process.exit(failed ? 1 : 0)
})
