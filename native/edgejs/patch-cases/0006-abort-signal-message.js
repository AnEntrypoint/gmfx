const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'case0006-'))
const file = path.join(dir, 'f.txt')
fs.writeFileSync(file, 'x')
let failed = false
for (const [label, signal] of [['{ aborted: false }', { aborted: false }], ['{ aborted: false, addEventListener: 1 }', { aborted: false, addEventListener: 1 }]]) {
  let shape
  try {
    fs.createReadStream(file, { signal }).destroy()
    shape = 'no error'
  } catch (error) {
    shape = { name: error.name, message: error.message }
  }
  const wanted = { name: 'TypeError', message: 'signal.addEventListener is not a function' }
  const ok = JSON.stringify(shape) === JSON.stringify(wanted)
  if (!ok) failed = true
  console.log(`${ok ? 'PASS' : 'FAIL'} createReadStream signal ${label}: ${JSON.stringify(shape)}${ok ? '' : ` (wanted ${JSON.stringify(wanted)})`}`)
}
fs.rmSync(dir, { recursive: true, force: true })
process.exit(failed ? 1 : 0)
