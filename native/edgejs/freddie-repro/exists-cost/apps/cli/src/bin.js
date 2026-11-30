import { existsSync } from 'node:fs'

const dirs = Array.from({ length: 100 }, (_, index) => '/workspace/tmp/fx/exists-cost/node_modules/missing-' + index + '/package.json')
const clock = typeof performance !== 'undefined' ? performance : Date
const calls = 10000
const started = clock.now()
let found = 0
for (let index = 0; index < calls; index += 1) if (existsSync(dirs[index % dirs.length])) found += 1
const elapsedMs = clock.now() - started
console.log('EXISTS_US ' + ((elapsedMs * 1000) / calls).toFixed(2) + ' calls ' + calls + ' found ' + found)
