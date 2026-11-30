import { createRequire } from 'fx:host/module'
const require = createRequire('/workspace/fx/fx/native/edgejs/freddie-repro/resolve/apps/cli/src/bin.js')
console.log('RESOLVED ' + require.resolve('tinylib/index.js'))
