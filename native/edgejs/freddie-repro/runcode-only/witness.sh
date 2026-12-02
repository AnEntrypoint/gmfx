#!/bin/sh
FX=$1
D=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d)
mkdir -p "$W/home"
python3 -I "$D/stub.py" "$W/port" "$W/req.json" > "$W/stub.log" 2>&1 &
STUB=$!
i=0
while [ ! -s "$W/port" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i+1)); done
P=$(cat "$W/port")
env -i PATH=/usr/bin:/bin HOME="$W/home" AI_GATEWAY_API_KEY=fake-runcode-key FX_GATEWAY_BASE_URL="http://127.0.0.1:$P" FX_GATEWAY_CHAT_URL="http://127.0.0.1:$P/v4/ai/language-model" FX_MODEL=openai/gpt-5 FX_PERMISSION_MODE=yolo FX_SOUND=0 FX_DISABLE_KEYCHAIN=1 FX_E2E_DISABLE_DOTENV=1 timeout 120 "$FX" ask --json "what tools do you have" > "$W/ask.out" 2>&1
python3 -I "$D/check.py" "$W/req.json" native
r=$?
kill $STUB 2>/dev/null
[ $r = 0 ] && echo RUNCODE_NATIVE_OK || { echo RUNCODE_NATIVE_FAIL; head -c 400 "$W/ask.out"; echo; echo "STUB:"; tail -c 300 "$W/stub.log"; }
exit 0
