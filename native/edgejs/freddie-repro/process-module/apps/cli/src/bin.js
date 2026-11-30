const info = JSON.parse(globalThis.fxHost.call('process_info', '{}'))
console.log('PROCESS_ARGV ' + JSON.stringify(info.argv.slice(2)))
