const results = []
const attempt = (size) => {
  try {
    const buffer = Buffer.allocUnsafeSlow(size)
    return { ok: true, length: buffer.length }
  } catch (error) {
    return { ok: false, code: error.code, name: error.constructor.name }
  }
}
let failed = false
const expect = (label, actual, wanted) => {
  const ok = JSON.stringify(actual) === JSON.stringify(wanted)
  if (!ok) failed = true
  console.log(`${ok ? 'PASS' : 'FAIL'} ${label}: ${JSON.stringify(actual)}${ok ? '' : ` (wanted ${JSON.stringify(wanted)})`}`)
}
const engine = process.versions.quickjs !== undefined || process.versions.v8 === '0.0.0-node.0'
expect('2**31-1 bytes can be allocated', attempt(2 ** 31 - 1).ok, true)
if (!engine) expect('2**32 bytes can be allocated', attempt(2 ** 32).ok, true)
expect('2**40 bytes fails with a RangeError ERR_MEMORY_ALLOCATION_FAILED', attempt(2 ** 40), { ok: false, code: 'ERR_MEMORY_ALLOCATION_FAILED', name: 'RangeError' })
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'case0004-')), 'ten.txt')
fs.writeFileSync(file, 'abcdefghij')
const read = new Promise((resolve) => {
  const events = []
  const stream = fs.createReadStream(file, { highWaterMark: 2 ** 31 - 1, encoding: 'utf8' })
  stream.on('data', (chunk) => events.push(`data ${chunk}`))
  stream.on('error', (error) => events.push(`error ${error.code}`))
  stream.on('close', () => resolve(events))
})
read.then((events) => {
  expect('createReadStream with highWaterMark 2**31-1 reads the file', events, ['data abcdefghij'])
  fs.rmSync(path.dirname(file), { recursive: true, force: true })
  process.exit(failed ? 1 : 0)
})
