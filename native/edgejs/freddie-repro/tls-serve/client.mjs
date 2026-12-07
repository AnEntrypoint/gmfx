const ca = process.env.FX_TLS_CA
const url = process.env.FX_TLS_URL
const trusted = await fetch(url, { caFile: ca, allowLoopback: true })
console.log('TLS_WITH ' + trusted.status + ' ' + (await trusted.text()))
try {
  await fetch(url, { allowLoopback: true })
  console.log('TLS_WITHOUT trusted')
} catch (error) {
  console.log('TLS_WITHOUT refused')
}
