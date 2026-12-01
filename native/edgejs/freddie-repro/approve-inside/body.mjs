const root = process.env.FX_WS
const inside = root + '/inside-approved.txt'
const outside = '/tmp/fx-approve-outside-' + process.pid + '.txt'
let inResult
try { await gm.write_file({ path: inside, content: 'IN' }); inResult = 'IN_WRITTEN' } catch (error) { inResult = 'IN_DENIED ' + String(error.message).slice(0, 60) }
let outResult
try { await gm.write_file({ path: outside, content: 'OUT' }); outResult = 'OUT_WRITTEN' } catch (error) { outResult = 'OUT_DENIED' }
console.log(inResult + ' ' + outResult)
