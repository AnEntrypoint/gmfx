#!/bin/sh
# usage: witness.sh <fx binary> ; prints TLS_WITH 200 TLS_OK and TLS_WITHOUT refused when caFile works
FX=$1
D=$(mktemp -d)
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$D/ca.key" -out "$D/ca.pem" -days 1 -subj /CN=fx-test-ca >/dev/null 2>&1
openssl req -newkey rsa:2048 -nodes -keyout "$D/srv.key" -out "$D/srv.csr" -subj /CN=127.0.0.1 >/dev/null 2>&1
printf 'subjectAltName=IP:127.0.0.1\nbasicConstraints=CA:FALSE\n' > "$D/ext.cnf"
openssl x509 -req -in "$D/srv.csr" -CA "$D/ca.pem" -CAkey "$D/ca.key" -CAserial "$D/ca.srl" -CAcreateserial -out "$D/srv.pem" -days 1 -extfile "$D/ext.cnf" >/dev/null 2>&1
echo "CA_CERTS $(grep -c 'BEGIN CERTIFICATE' "$D/ca.pem") CHAIN $(openssl verify -CAfile "$D/ca.pem" "$D/srv.pem" 2>&1 | tail -1)"
PORT=18443
cat > "$D/server.cjs" <<EOF
const https = require('node:https')
const fs = require('node:fs')
https.createServer({ key: fs.readFileSync('$D/srv.key'), cert: fs.readFileSync('$D/srv.pem') }, (req, res) => res.end('TLS_OK')).listen($PORT, '127.0.0.1')
EOF
node "$D/server.cjs" &
S=$!
sleep 1
FX_TLS_CA="$D/ca.pem" FX_TLS_PORT=$PORT timeout -s KILL 60 "$FX" run-code --file /workspace/fx/fx/native/edgejs/freddie-repro/tls-cafile/body.mjs --permission-mode yolo
RC=$?
kill $S 2>/dev/null
rm -rf "$D"
echo "TLS_WITNESS_RC $RC"
