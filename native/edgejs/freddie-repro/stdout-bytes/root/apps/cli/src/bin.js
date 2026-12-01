process.stdout.write(new TextEncoder().encode('{"ok":1}\n'))
process.stdout.write(new Uint8Array([0xc3]))
process.stdout.write(new Uint8Array([0xa9, 0x0a]))
console.log('STDOUT_BYTES_DONE')
