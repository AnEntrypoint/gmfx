const root = process.env.FX_WS
const inside = root + '/inside-approved.txt'
const outside = '/tmp/fx-approve-outside-' + process.pid + '.txt'
const reply = async (path, base64) => {
  const result = await gm.fs_write({ path, base64 })
  return result && result.ok === false ? 'DENIED' : 'WRITTEN'
}
const inResult = await reply(inside, 'SU4=')
const outResult = await reply(outside, 'T1VU')
console.log('IN_' + inResult + ' OUT_' + (outResult === 'DENIED' ? 'DENIED' : 'WRITTEN'))
