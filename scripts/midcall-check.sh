set -u
FX=$1
W=$2
rm -rf "$W"
mkdir -p "$W/home/.fx"
node scripts/fixtures/fx-stub-run.mjs "$W/port" "$W/count" > "$W/stub.log" 2>&1 &
SP=$!
i=0
while [ ! -s "$W/port" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
PORT=$(cat "$W/port")
cat > "$W/home/.fx/settings.json" <<EOF
{"providers":{"stubo":{"protocol":"openai-chat-completions","base_url":"http://127.0.0.1:$PORT/v1/","auth":{"type":"none"}}},"provider":"stubo","models":{"stubo":"stub/model"}}
EOF
HOME="$W/home" timeout 600 "$FX" ask --permission-mode yolo "[cut:mid-call] build it" > "$W/out" 2>&1
rc=$?
sleep 1
kill $SP 2>/dev/null
cnt=$(cat "$W/count" 2>/dev/null || echo 0)
echo "MIDCALL rc=$rc streams=$cnt"
if [ $rc -ne 124 ] && [ "$cnt" -ge 1 ] && [ "$cnt" -le 6 ] && grep -qi "incomplete\|interrupted\|ended early\|connection closed" "$W/out"; then echo MIDCALL_DONE 0; exit 0; fi
echo MIDCALL_DONE 1
exit 1
