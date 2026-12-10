import { spawn } from "node:child_process";

const loopbackHosts = new Set(["localhost", "127.0.0.1", "::1", "[::1]"]);

export function httpsProxyFromProcess() {
  const env = globalThis.process?.env;
  if (!env) return null;
  const value = env.HTTPS_PROXY || env.https_proxy || "";
  return value.length > 0 ? value : null;
}

export function routesThroughCurl(url, httpsProxy) {
  const target = new URL(String(url));
  if (target.protocol !== "https:") return false;
  if (loopbackHosts.has(target.hostname)) return false;
  return typeof httpsProxy === "string" && httpsProxy.length > 0;
}

export function curlFetch(url, init = {}, httpsProxy) {
  return new Promise((resolve, reject) => {
    const headers = new Headers(init.headers ?? {});
    const args = ["-sS", "-i", "--proxy", String(httpsProxy), "-X", String(init.method ?? "GET").toUpperCase(), "--data-binary", "@-"];
    for (const [name, value] of headers) args.push("-H", `${name}: ${value}`);
    args.push(String(url));
    const child = spawn("curl", args, { stdio: ["pipe", "pipe", "pipe"] });
    const out = [];
    const err = [];
    child.stdout.on("data", (chunk) => out.push(chunk));
    child.stderr.on("data", (chunk) => err.push(chunk));
    child.on("error", reject);
    child.on("close", (code) => {
      if (code !== 0) return reject(new Error(`curl exited ${code}: ${Buffer.concat(err).toString("utf8").trim()}`));
      const raw = Buffer.concat(out);
      const split = raw.indexOf("\r\n\r\n");
      if (split < 0) return reject(new Error("curl returned no HTTP head"));
      const head = raw.subarray(0, split).toString("latin1").split("\r\n");
      const status = Number(head[0].split(" ")[1]);
      const responseHeaders = new Headers();
      for (const line of head.slice(1)) {
        const colon = line.indexOf(":");
        if (colon > 0) responseHeaders.append(line.slice(0, colon).trim(), line.slice(colon + 1).trim());
      }
      resolve(new Response(raw.subarray(split + 4), { status, headers: responseHeaders }));
    });
    const body = init.body;
    if (body === undefined || body === null) child.stdin.end();
    else child.stdin.end(typeof body === "string" || body instanceof Uint8Array ? body : String(body));
  });
}

export function hostFetchForEnvironment(fetch, httpsProxy) {
  return (input, init) => {
    const url = typeof input === "string" || input instanceof URL ? String(input) : input.url;
    if (routesThroughCurl(url, httpsProxy)) return curlFetch(url, { ...init, headers: init?.headers ?? (input?.headers ?? undefined) }, httpsProxy);
    return fetch(input, init);
  };
}
