import json, os, subprocess, sys, tempfile
env_path = os.environ.get("FX_LIVE_ENV", "/workspace/fxtest/.env")
binary = os.environ.get("FX_BIN", "/workspace/tmp/fx/live/edge/prefix/bin/fx")
prompt = "Call run_code, and inside its body call gm.process_info({}) and return the pid. Reply with only the number."
verb = "process_info"


def read_env(path):
    values = {}
    for raw in open(path, encoding="utf-8"):
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        value = value.strip()
        if value[:1] in "\"'":
            value = value[1:]
        if value[-1:] in "\"'":
            value = value[:-1]
        values[key.strip()] = value
    return values


def run_code_verb_results(log_path):
    verbs = []
    for line in open(log_path, encoding="utf-8"):
        record = json.loads(line)
        if record.get("kind") != "item" or record.get("type") != "tool_result":
            continue
        result = record.get("data") or {}
        if result.get("tool_name") != "run_code" or result.get("status") != "success":
            continue
        if result.get("completeness") != "complete":
            continue
        body = json.loads(result["preview"])
        for call in body.get("calls", []):
            verbs.append((call.get("verb"), call.get("ok") is True))
    return verbs


def main():
    values = read_env(env_path)
    root = tempfile.mkdtemp(prefix="fx-live-")
    home = os.path.join(root, "home")
    os.makedirs(os.path.join(home, ".fx"), exist_ok=True)
    base = values["URL"].rstrip("/")
    if not base.endswith("/v1"):
        base += "/openai/v1"
    with open(os.path.join(home, ".fx", "settings.json"), "w", encoding="utf-8") as handle:
        json.dump({"providers": {"synthetic": {"protocol": "openai-chat-completions", "base_url": base, "auth": {"type": "bearer", "env": "FXTEST_SYNTH_KEY"}}}}, handle)
    env = {
        "PATH": "/usr/bin:/bin",
        "HOME": home,
        "FXTEST_SYNTH_KEY": values["APIKEY"],
        "FX_PROVIDER": "synthetic",
        "FX_MODEL": values["MODEL"],
        "FX_PERMISSION_MODE": "yolo",
        "FX_SOUND": "0",
        "FX_DISABLE_KEYCHAIN": "1",
        "FX_E2E_DISABLE_DOTENV": "1",
    }
    for name in ("HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY", "http_proxy", "https_proxy", "no_proxy", "ALL_PROXY", "all_proxy"):
        if name in os.environ:
            env[name] = os.environ[name]
    out_path = os.path.join(root, "ask.out")
    with open(out_path, "wb") as out:
        completed = subprocess.run([binary, "ask", "--json", prompt], env=env, stdout=out, stderr=subprocess.STDOUT, timeout=300, check=False)
    sessions = os.path.join(home, ".fx", "sessions", "v2")
    logs = [os.path.join(sessions, name, "log.jsonl") for name in os.listdir(sessions) if os.path.isfile(os.path.join(sessions, name, "log.jsonl"))] if os.path.isdir(sessions) else []
    results = [item for log in logs for item in run_code_verb_results(log)]
    witnessed = any(name == verb and ok for name, ok in results)
    print("LIVE_RC", completed.returncode)
    print("LIVE_RUN_CODE_VERB_CALLS", json.dumps(results))
    print("LIVE_PASS" if completed.returncode == 0 and witnessed else "LIVE_FAIL")
    return 0 if completed.returncode == 0 and witnessed else 1


if __name__ == "__main__":
    sys.exit(main())
