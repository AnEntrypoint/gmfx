import { watch } from 'node:fs'
const lines = []
const attempt = (label, path) => {
  try {
    const watcher = watch(path)
    watcher.close()
    lines.push(label + ' ok')
  } catch (error) {
    lines.push(label + ' ' + (String(error.message).includes("refused for '/'") ? 'root refused' : 'missing err ' + error.message))
  }
}
attempt('tmp', '/tmp')
attempt('missing parents', '/tmp/fx-no-such-parent-xyz/a/b')
attempt('root', '/')
console.log(lines.join('\n'))
