const { Readable } = require('node:stream')
const old = { hello(name) { return `hi ${name}` }, on() { return this }, value: 3 }
const wrapped = new Readable({ read() {} }).wrap(old)
const actual = [typeof wrapped.hello, wrapped.hello ? wrapped.hello('there') : null, typeof wrapped.value]
const wanted = ['function', 'hi there', 'undefined']
const ok = JSON.stringify(actual) === JSON.stringify(wanted)
console.log(`${ok ? 'PASS' : 'FAIL'} Readable.wrap forwards the first own function key: ${JSON.stringify(actual)}${ok ? '' : ` (wanted ${JSON.stringify(wanted)})`}`)
process.exit(ok ? 0 : 1)
