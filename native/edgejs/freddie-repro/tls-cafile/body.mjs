const ca = process.env.FX_TLS_CA
const url = 'https://127.0.0.1:' + process.env.FX_TLS_PORT + '/'
const trusted = await fetch(url, { caFile: ca, allowLoopback: true })
console.log('TLS_WITH ' + trusted.status + ' ' + (await trusted.text()))
try {
  await fetch(url, { allowLoopback: true })
  console.log('TLS_WITHOUT trusted')
} catch (error) {
  console.log('TLS_WITHOUT refused')
}
try {
  await fetch(url, { caFile: '/nonexistent/fx-ca.pem', allowLoopback: true })
  console.log('MISSING_CA ok')
} catch (error) {
  console.log('MISSING_CA ' + String(error.message).slice(0, 120))
}
