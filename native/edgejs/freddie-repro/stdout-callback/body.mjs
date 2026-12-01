import host from 'fx:host'
const proc = host.modules.process
const out = []
out.push('hostProcess=' + typeof proc + ' stdout=' + typeof proc.stdout)
proc.stdout.write('host-first\n', err => process.stderr.write('HCB1 ' + String(err) + '\n'))
proc.stdout.write('host-second\n', err => process.stderr.write('HCB2 ' + String(err) + '\n'))
process.stderr.write(out.join(' ') + '\n')
