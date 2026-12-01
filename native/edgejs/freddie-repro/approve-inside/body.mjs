const root = process.env.FX_WS
const inside = root + '/inside-approved.txt'
const outside = '/tmp/fx-approve-outside-' + process.pid + '.txt'
let inResult
try { await gm.fs_write({ path: inside, base64: 'SU4=' }); inResult = 'IN_WRITTEN' } catch (error) { inResult = 'IN_DENIED ' + String(error.message).slice(0, 80) }
let outResult
try { await gm.fs_write({ path: outside, base64: 'T1VU' }); outResult = 'OUT_WRITTEN' } catch (error) { outResult = 'OUT_DENIED' }
console.log(inResult + ' ' + outResult)
