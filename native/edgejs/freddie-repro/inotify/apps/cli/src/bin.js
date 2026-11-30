const ids = []
for (let i = 0; i < 20; i++) ids.push(JSON.parse(fxHost.call('watch_start', JSON.stringify({ path: '/tmp' }))).id)
console.log('WATCHES ' + ids.length)
await new Promise((resolve) => setTimeout(resolve, 4000))
for (const id of ids) fxHost.call('watch_close', JSON.stringify({ id }))
console.log('CLOSED ' + ids.length)
