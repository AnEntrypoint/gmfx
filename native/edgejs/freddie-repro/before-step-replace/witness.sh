#!/bin/sh
FX=$1
D=$(mktemp -d)
cat > "$D/server.cjs" <<'EOF'
const http = require('node:http')
const fs = require('node:fs')
const out = process.argv[2]
const frame = (delta, finish) => 'data: ' + JSON.stringify({ id: 'c1', object: 'chat.completion.chunk', model: 'fake-model', choices: [{ index: 0, delta, finish_reason: finish ?? null }] }) + '\n\n'
http.createServer((req, res) => {
  let body = ''
  req.on('data', (part) => { body += part })
  req.on('end', () => {
    fs.appendFileSync(out, body + '\n')
    res.writeHead(200, { 'content-type': 'text/event-stream' })
    res.write(frame({ role: 'assistant', content: '' }))
    res.write(frame({ content: 'FAKE-ANSWER' }))
    res.write(frame({}, 'stop'))
    res.end('data: [DONE]\n\n')
  })
}).listen(18444, '127.0.0.1')
EOF
node "$D/server.cjs" "$D/requests.log" &
S=$!
sleep 1
OUT=$(FX_STEP_BASE=http://127.0.0.1:18444 timeout -s KILL 90 "$FX" run-code --file /workspace/fx/fx/native/edgejs/freddie-repro/before-step-replace/body.mjs --permission-mode yolo 2>&1)
RC=$?
kill $S 2>/dev/null
REQ=$(head -n 1 "$D/requests.log" 2>/dev/null)
echo "$OUT" | head -c 400
if [ $RC -eq 0 ] && printf '%s' "$REQ" | grep -q 'TRUNCATED-HISTORY' && ! printf '%s' "$REQ" | grep -q 'say hi'; then echo "BEFORE_STEP_REPLACE_OK"; else echo "BEFORE_STEP_REPLACE_FAIL rc=$RC"; printf '%s' "$REQ" | head -c 400; echo; fi
rm -rf "$D"
