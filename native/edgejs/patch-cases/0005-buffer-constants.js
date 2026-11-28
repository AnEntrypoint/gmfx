const { constants } = require('node:buffer')
const actual = [constants.MAX_LENGTH, constants.MAX_STRING_LENGTH]
const wanted = [9007199254740991, 536870888]
const ok = JSON.stringify(actual) === JSON.stringify(wanted)
console.log(`${ok ? 'PASS' : 'FAIL'} buffer.constants MAX_LENGTH and MAX_STRING_LENGTH: ${JSON.stringify(actual)}${ok ? '' : ` (wanted ${JSON.stringify(wanted)})`}`)
process.exit(ok ? 0 : 1)
