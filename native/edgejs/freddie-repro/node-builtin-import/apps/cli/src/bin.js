import * as fs from 'node:fs'
import process from 'node:process'
console.log('NODE_BUILTINS ' + typeof fs.readFileSync + ' ' + typeof process.argv)
