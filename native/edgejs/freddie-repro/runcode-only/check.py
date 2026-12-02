import json, sys
mode = sys.argv[2] if len(sys.argv) > 2 else "native"
try:
    body = json.load(open(sys.argv[1]))
except Exception as error:
    print(f"{mode.upper()}_TOOLS_FAIL no request body: {error}")
    sys.exit(1)
names = [(tool.get("function") or tool).get("name") for tool in body.get("tools", [])]
ok = "run_code" in names and set(names) <= {"run_code", "vision"}
print(f"{mode.upper()}_TOOLS {json.dumps(names)} {'OK' if ok else 'FAIL'}")
sys.exit(0 if ok else 1)
