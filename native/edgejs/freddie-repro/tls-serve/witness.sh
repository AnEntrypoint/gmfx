#!/bin/sh
# usage: witness.sh <fx binary>
# Serves TLS from fx (serve_listen with cert and key), fetches it from another fx process with caFile,
# and fetches an external openssl s_server with caFile. Prints LISTEN, ACCEPT, TLS_WITH and the s_server line.
FX=$1
HERE=$(cd "$(dirname "$0")" && pwd)
D=$(mktemp -d)
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$D/ca.key" -out "$D/ca.pem" -days 1 -subj /CN=fx-tls-serve-ca >/dev/null 2>&1
openssl req -newkey rsa:2048 -nodes -keyout "$D/srv.key" -out "$D/srv.csr" -subj /CN=127.0.0.1 >/dev/null 2>&1
printf 'subjectAltName=IP:127.0.0.1\nbasicConstraints=CA:FALSE\n' > "$D/ext.cnf"
openssl x509 -req -in "$D/srv.csr" -CA "$D/ca.pem" -CAkey "$D/ca.key" -CAserial "$D/ca.srl" -CAcreateserial -out "$D/srv.pem" -days 1 -extfile "$D/ext.cnf" >/dev/null 2>&1
PORT=18453
PEER_PORT=18454
HOME="$D/home" FX_TLS_CERT="$D/srv.pem" FX_TLS_KEY="$D/srv.key" FX_TLS_PORT=$PORT timeout -s KILL 60 "$FX" run-code --file "$HERE/server.mjs" --permission-mode yolo > "$D/server.out" 2>&1 &
S=$!
sleep 1
HOME="$D/home" FX_TLS_CA="$D/ca.pem" FX_TLS_URL="https://127.0.0.1:$PORT/" timeout -s KILL 60 "$FX" run-code --file "$HERE/client.mjs" --permission-mode yolo > "$D/client.out" 2>&1
echo "FX_SERVE_CLIENT_RC $?"
wait $S 2>/dev/null
cat "$D/server.out" | grep -o 'LISTEN[^"]*"[^}]*}\|ACCEPT[^}]*}' | head -3
grep -o 'TLS_WITH[^\\]*' "$D/client.out" | head -1
openssl s_server -accept $PEER_PORT -cert "$D/srv.pem" -key "$D/srv.key" -www -quiet > "$D/peer.out" 2>&1 &
P=$!
sleep 1
HOME="$D/home" FX_TLS_CA="$D/ca.pem" FX_TLS_URL="https://127.0.0.1:$PEER_PORT/" timeout -s KILL 60 "$FX" run-code --file "$HERE/client.mjs" --permission-mode yolo > "$D/peer-client.out" 2>&1
grep -o 'TLS_WITH [0-9]*' "$D/peer-client.out" | head -1
kill $P 2>/dev/null
rm -rf "$D"
