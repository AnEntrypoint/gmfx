const cert = process.env.FX_TLS_CERT
const key = process.env.FX_TLS_KEY
const port = Number(process.env.FX_TLS_PORT)
const listening = await gm.serve_listen({ host: '127.0.0.1', port, cert, key })
console.log('LISTEN ' + JSON.stringify({ ok: listening.ok, tls: listening.tls, error: listening.error ?? null }))
if (listening.ok) {
  const accepted = await gm.serve_accept({ id: listening.id })
  console.log('ACCEPT ' + JSON.stringify({ ok: accepted.ok, method: accepted.method ?? null, path: accepted.path ?? null, error: accepted.error ?? null }))
  if (accepted.ok) await gm.serve_respond({ conn: accepted.conn, status: 200, body: 'TLS_SERVE_OK' })
}
