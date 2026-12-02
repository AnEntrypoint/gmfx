import http.server, json, os, socketserver, sys
port_file, req_file = sys.argv[1], sys.argv[2]
CHUNKS = [
    {"type": "text-delta", "id": "c1", "delta": "CAPTURED"},
    {"type": "finish", "finishReason": {"unified": "stop", "raw": "stop"}, "usage": {"inputTokens": {"total": 1}, "outputTokens": {"total": 1}}},
]
CATALOG = {"object": "list", "data": [{"id": "openai/gpt-5", "object": "model", "created": 0, "owned_by": "openai", "type": "language", "name": "GPT-5", "description": "stub", "context_window": 128000, "max_tokens": 8192, "pricing": {"input": "0", "output": "0"}}]}
class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"
    def _json(self, body, status=200):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("connection", "close")
        self.end_headers()
        self.wfile.write(data)
    def do_GET(self):
        self._json(CATALOG)
    def read_body(self):
        if "chunked" in self.headers.get("transfer-encoding", "").lower():
            parts = []
            while True:
                size = int(self.rfile.readline().strip().split(b";")[0], 16)
                if size == 0:
                    self.rfile.readline()
                    break
                parts.append(self.rfile.read(size))
                self.rfile.readline()
            return b"".join(parts)
        return self.rfile.read(int(self.headers.get("content-length", "0")))
    def do_POST(self):
        body = self.read_body()
        sys.stderr.write("POST %s %d\n" % (self.path, len(body)))
        sys.stderr.flush()
        try:
            has_tools = bool(json.loads(body).get("tools"))
        except Exception:
            has_tools = False
        if has_tools and not os.path.exists(req_file):
            with open(req_file, "wb") as out:
                out.write(body)
        data = b"".join(b"data: " + json.dumps(chunk).encode() + b"\n\n" for chunk in CHUNKS) + b"data: [DONE]\n\n"
        self.send_response(200)
        self.send_header("content-type", "text/event-stream")
        self.send_header("connection", "close")
        self.end_headers()
        self.wfile.write(data)
    def log_message(self, *args):
        pass
class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
server = Server(("127.0.0.1", 0), Handler)
with open(port_file, "w") as out:
    out.write(str(server.server_port))
server.serve_forever()
