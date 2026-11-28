const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'case0001-'))
fs.symlinkSync('missing.txt', path.join(root, 'dangling'))
const link = path.join(root, 'dangling')
let failed = false
const expect = (label, actual, wanted) => {
  const ok = actual === wanted
  if (!ok) failed = true
  console.log(`${ok ? 'PASS' : 'FAIL'} ${label}: ${JSON.stringify(actual)}${ok ? '' : ` (wanted ${JSON.stringify(wanted)})`}`)
}
try { fs.statSync(link) } catch (error) {
  expect('statSync message names the link, not its target', error.message.replaceAll(root, 'ROOT'), "ENOENT: no such file or directory, stat 'ROOT/dangling'")
  expect('statSync error.path is the link', error.path.replaceAll(root, 'ROOT'), 'ROOT/dangling')
}
fs.promises.stat(link).catch((error) => {
  expect('promises.stat message names the link', error.message.replaceAll(root, 'ROOT'), "ENOENT: no such file or directory, stat 'ROOT/dangling'")
}).finally(() => {
  fs.rmSync(root, { recursive: true, force: true })
  process.exit(failed ? 1 : 0)
})
