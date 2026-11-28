const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'case0002-'))
const existing = path.join(root, 'existing')
fs.writeFileSync(existing, 'x')
let failed = false
const expect = (label, actual, wanted) => {
  const ok = JSON.stringify(actual) === JSON.stringify(wanted)
  if (!ok) failed = true
  console.log(`${ok ? 'PASS' : 'FAIL'} ${label}: ${JSON.stringify(actual)}${ok ? '' : ` (wanted ${JSON.stringify(wanted)})`}`)
}
const shape = (error) => ({ message: error.message.replaceAll(root, 'ROOT'), path: error.path, dest: error.dest?.replaceAll(root, 'ROOT') })
const wanted = { message: "EEXIST: file already exists, symlink 'real.txt' -> 'ROOT/existing'", path: 'real.txt', dest: 'ROOT/existing' }
try { fs.symlinkSync('real.txt', existing) } catch (error) { expect('symlinkSync message, path and dest', shape(error), wanted) }
fs.promises.symlink('real.txt', existing).catch((error) => {
  expect('promises.symlink message, path and dest', shape(error), wanted)
}).finally(() => {
  fs.rmSync(root, { recursive: true, force: true })
  process.exit(failed ? 1 : 0)
})
