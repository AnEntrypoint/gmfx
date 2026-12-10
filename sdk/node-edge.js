const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;

export function createNodeEdge() {
  let verbCall = null;
  const verbs = (request) => ({
    shell: async (args) => {
      if (!verbCall) throw new Error("node edge has no host verb channel");
      const reply = await verbCall(request.handle, "run_command", JSON.stringify({ command: String(args?.command ?? "") }));
      const parsed = JSON.parse(reply);
      if (parsed && parsed.ok === false) throw new Error(String(parsed.error ?? "shell failed"));
      return parsed && typeof parsed.text === "string" ? JSON.parse(parsed.text) : parsed;
    },
  });
  return {
    available: () => 1,
    cancel: () => 0,
    attachVerbs(call) {
      verbCall = call;
    },
    async run(requestJson) {
      const request = JSON.parse(requestJson);
      const gm = verbs(request);
      const logs = [];
      const console = { log: (...items) => logs.push(items.map(String).join(" ")) };
      try {
        const make = new AsyncFunction("return (" + request.source + ");");
        const body = await make();
        const unavailable = () => { throw new Error("module loading is not available in the node edge"); };
        const value = await (typeof body === "function" ? body(gm, unavailable, undefined) : body);
        return JSON.stringify({
          value: value === undefined ? null : JSON.stringify(value),
          error: null,
          exit_code: 0,
          console: logs.join("\n"),
        });
      } catch (error) {
        return JSON.stringify({ value: null, error: String(error?.message ?? error), exit_code: 1, console: logs.join("\n") });
      }
    },
  };
}
