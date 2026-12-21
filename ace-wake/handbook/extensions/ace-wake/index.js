// Pi is an adapter to the installed ace-watch contract. It owns no wake state.
import fs from "node:fs";
import { createHash } from "node:crypto";
import path from "node:path";
import { execFile, spawn } from "node:child_process";
import { promisify } from "node:util";
const execute = promisify(execFile);
const sha = text => createHash("sha256").update(text).digest("hex");

export default function (pi, ports = {}) {
  let current, generation = 0;
  const env = ports.env ?? process.env;
  const executable = ports.executable ?? env.ACE_WATCH_EXECUTABLE ?? "ace-watch";
  const runCLI = ports.runCLI ?? (async (argv, { cwd, input }) => {
    if (input === undefined) {
      const { stdout } = await execute(executable, argv, { cwd, timeout: 130000, maxBuffer: 16 * 1024 * 1024 });
      return JSON.parse(stdout);
    }
    return new Promise((resolve, reject) => {
      const child = execFile(executable, argv, { cwd, timeout: 130000, maxBuffer: 16 * 1024 * 1024 },
        (error, stdout) => { if (error) reject(new Error("ace-watch state import refused")); else {
          try { resolve(JSON.parse(stdout)); } catch { reject(new Error("Invalid ace-watch response")); }
        } });
      child.stdin.end(JSON.stringify(input));
    });
  });
  const startRunner = ports.startRunner ?? ((argv, options) => spawn(executable, argv,
    { cwd: options.cwd, stdio: ["pipe", "pipe", "pipe"] }));
  const notify = (ctx, text, kind = "info") => ctx.ui?.notify?.(text, kind);
  const busy = scope => scope.running || scope.compacting || !scope.ctx.model ||
    !scope.ctx.isIdle() || scope.ctx.hasPendingMessages();
  const queueBusy = scope => scope.compacting || !scope.ctx.model ||
    (!scope.running && (!scope.ctx.isIdle() || scope.ctx.hasPendingMessages()));
  function invoke(scope, args, { operator = false, present = false, input } = {}) {
    const target = operator ? scope.operator : scope.target;
    const argv = ["--actor", scope.actor, "--target", target, "--json", ...(present ? ["--present"] : []), ...args];
    const result = scope.queue.then(() => runCLI(argv, { cwd: scope.ctx.cwd, input }));
    scope.queue = result.catch(() => {});
    return result.then(value => {
      if (value?.schema !== "ace.watch.result/v1") throw new Error("Incompatible ace-watch CLI; install the matching runtime");
      return value;
    });
  }
  async function readiness(scope) {
    if (scope !== current) return;
    const mode = busy(scope) ? (scope.running && !queueBusy(scope) ? "active" : "busy") : "ready";
    if (scope.lastReadiness === mode) return;
    await invoke(scope, ["delivery", mode]);
    scope.lastReadiness = mode;
  }
  async function deliver(scope, result) {
    for (const event of result.events ?? []) {
      if (scope !== current || (event.kind === "eyes" ? busy(scope) : queueBusy(scope))) {
        await invoke(scope, ["delivery", "reject", event.id]); await readiness(scope); continue;
      }
      scope.attempts.set(event.text, event.id);
      try {
        const accepted = await pi.sendUserMessage(event.text, { deliverAs: "followUp" });
        if (accepted === false) {
          scope.attempts.delete(event.text); await invoke(scope, ["delivery", "reject", event.id]);
        }
      } catch {
        await invoke(scope, ["delivery", "uncertain"]);
        notify(scope.ctx, "Wake delivery uncertain; inspect ace-watch eyes status and reconcile before resume", "error");
      }
    }
  }
  async function stop(scope) {
    if (!scope) return;
    clearInterval(scope.readinessTimer);
    scope.child?.stdin?.end();
    if (scope.child) await new Promise(resolve => {
      const timer = setTimeout(() => { scope.child.kill("SIGTERM"); resolve(); }, 3000);
      timer.unref?.();
      scope.child.once("exit", () => { clearTimeout(timer); resolve(); });
      if (scope.child.exitCode !== null && scope.child.exitCode !== undefined) { clearTimeout(timer); resolve(); }
    });
    await scope.queue;
  }
  async function bind(ctx) {
    const ticket = ++generation;
    const old = current; current = undefined; await stop(old);
    if (ticket !== generation) return;
    const session = ctx.sessionManager.getSessionId?.() ?? `pid-${process.pid}`;
    const configPath = env.ACE_OVERSEER_EYES_CONFIG;
    if (configPath && path.resolve(configPath) !== path.join(path.resolve(ctx.cwd), ".ace-local/overseer/eyes.json"))
      throw new Error("Eyes configuration belongs to another coordinator root");
    const config = configPath ? JSON.parse(fs.readFileSync(configPath, "utf8")) : undefined;
    const actor = config?.recipient ?? `pi-${session}`;
    const scope = { ctx, actor, target: `pi:${session}`, operator: `operator:${session}`,
      queue: Promise.resolve(), attempts: new Map(), running: false, compacting: false,
      terminalInputs: [], consumed: [], completed: false };
    current = scope;
    const branch = ctx.sessionManager.getBranch();
    const legacy = kind => [...branch].reverse().find(entry => entry.type === "custom" && entry.customType === kind)?.data;
    await invoke(scope, ["state", "import"], { input: {session, eyes: legacy("ace-wake-eyes"), subscriptions: legacy("ace-wake")} });
    const bound = await invoke(scope, ["delivery", "ready", "--pid", String(process.pid)]);
    await invoke(scope, ["delivery", "busy"]);
    const processBinding = bound.binding && { pid: bound.binding.pid, startedAt: bound.binding.started_at };
    pi.appendEntry("ace-wake-eyes-binding", { ownerCwd: path.resolve(ctx.cwd), process: processBinding,
      actor, statePath: bound.state_path, target: scope.target });
    if (configPath) await invoke(scope, ["eyes", "start", "--config", configPath]);
    if (ticket !== generation) return;
    const child = startRunner(["--actor", actor, "--target", scope.target, "--json", "run", "--attached"], { cwd: ctx.cwd });
    scope.child = child;
    let buffer = "";
    child.stdout.setEncoding("utf8");
    child.stdout.on("data", chunk => {
      buffer += chunk;
      if (buffer.length > 4 * 1024 * 1024) { child.kill("SIGTERM"); return; }
      let end;
      while ((end = buffer.indexOf("\n")) >= 0) {
        const line = buffer.slice(0, end); buffer = buffer.slice(end + 1);
        try { void deliver(scope, JSON.parse(line)).catch(() => {}); }
        catch { notify(ctx, "Invalid ace-watch runner output", "error"); }
      }
    });
    child.stderr.on("data", () => {
      if (scope === current) ctx.ui?.setStatus?.("ace-eyes", "wake source degraded; inspect ace-watch status");
    });
    child.on("error", () => notify(ctx, "ace-watch unavailable; install the matching ace-wake gem", "error"));
    child.on("exit", () => { if (scope === current) ctx.ui?.setStatus?.("ace-eyes", "wake runner stopped"); });
    await readiness(scope);
    // Local capability/idle transitions need no model turn. Only a changed
    // readiness value calls the CLI; unchanged ticks perform no subprocess IO.
    scope.readinessTimer = setInterval(() => { void readiness(scope).catch(() => {}); }, 1000);
    scope.readinessTimer.unref?.();
  }
  async function ensure(ctx) { if (!current) await bind(ctx); return current; }
  for (const event of ["session_start", "session_tree"]) pi.on(event, async (_event, ctx) => {
    try { await bind(ctx); }
    catch { notify(ctx, "Wake initialization refused; inspect installed ace-watch and actor state", "error"); }
  });
  pi.on("session_shutdown", async () => { generation++; const old = current; current = undefined; await stop(old); });
  pi.on("agent_start", async () => { if (current) { current.running = true; await readiness(current); } });
  // Strip the transport envelope before Pi persists or renders it. A queued
  // input is not proof of consumption. Match the exact subsequent user text.
  pi.on("input", async event => {
    const scope = current;
    if (!scope || event.source !== "interactive") return;
    const match = /^\[ace-hitl:v1:([a-f0-9]{64})\]\n(\[HITL (?:report |question\])[^]*)$/.exec(event.text);
    if (!match) return;
    const [, token, text] = match;
    scope.terminalInputs.push({ body: sha(text), receipt: sha(token + ":" + text) });
    if (scope.terminalInputs.length > 32) scope.terminalInputs.shift();
    return { action: "transform", text };
  });
  pi.on("agent_settled", async event => {
    const scope = current; if (!scope) return;
    const receipts = scope.completed && !event.aborted ? scope.consumed.slice(-32) : [];
    scope.terminalInputs = []; scope.consumed = []; scope.completed = false;
    scope.running = false;
    try { await invoke(scope, ["delivery", "settle", ...receipts]); }
    catch (error) {
      // A refused receipt must never strand a live owner in busy mode.
      if (!receipts.length) throw error;
      await invoke(scope, ["delivery", "settle"]);
      notify(scope.ctx, "HITL receipt refused; Eyes may repeat this notification", "warning");
    }
    scope.lastReadiness = undefined; await readiness(scope);
  });
  pi.on("message_start", async event => {
    const scope = current; if (!scope || event.message?.role !== "user") return;
    const content = event.message.content;
    const text = typeof content === "string" ? content : (content ?? []).filter(row => row.type === "text").map(row => row.text).join("");
    scope.completed = false;
    if (scope.terminalInputs.length) {
      const body = sha(text);
      const index = scope.terminalInputs.findIndex(row => row.body === body);
      if (index >= 0) scope.consumed.push(scope.terminalInputs.splice(index, 1)[0].receipt);
    }
    const id = scope.attempts.get(text);
    if (id) { scope.attempts.delete(text); await invoke(scope, ["delivery", "confirm", id]); }
  });
  pi.on("session_before_compact", async event => {
    if (event.reason === "manual" && current) { current.compacting = true; await invoke(current, ["delivery", "suspend"]); }
  });
  for (const event of ["session_compact", "session_compact_failed"]) pi.on(event, async () => {
    if (current) { current.compacting = false; await invoke(current, ["delivery", "settle"]); current.lastReadiness = undefined; await readiness(current); }
  });
  pi.on("message_end", async event => {
    if (current && event.message?.role === "assistant") current.completed = event.message.stopReason === "stop";
    if (current && event.message?.role === "assistant" && event.message.stopReason === "error")
      await invoke(current, ["delivery", "quota", "--message", String(event.message.errorMessage ?? "")]);
  });
  for (const kind of ["loop", "watch", "eyes"]) pi.registerCommand(kind, {
    description: `Operate ${kind} through ace-watch; see ace-watch --help`,
    handler: async (raw, ctx) => {
      try {
        const scope = await ensure(ctx);
        const resume = kind === "eyes" && /^\s*resume(?:\s|$)/.test(raw);
        const result = await invoke(scope, [kind, "--command-string", raw], { operator: !resume, present: !resume });
        if (resume && result.events.length) await deliver(scope, result);
        else notify(ctx, result.text);
      } catch { notify(ctx, `${kind} refused; inspect ace-watch status or ace-watch --help`, "error"); }
    },
  });
  pi.registerTool?.({ name: "ace_eyes", label: "Eyes observation",
    description: "Operate the installed ace-watch Eyes owner. Status is compact. ACK uses only revisions presented to this model session. Observation starts no model.",
    parameters: { type: "object", properties: {
      action: { type: "string", enum: ["start", "observe", "status", "ack", "process-reports", "deadline", "cancel", "resume", "retire"] },
      configPath: { type: "string" }, id: { type: "string" }, filter: { type: "string" },
      revision: { type: "string" }, at: { type: "integer" }, quotaVerified: { type: "boolean" },
    }, required: ["action"], additionalProperties: false },
    execute: async (_id, args, _signal, _onUpdate, ctx) => {
      const scope = await ensure(ctx);
      const argv = ["eyes", args.action];
      if (args.action === "start") argv.push("--config", args.configPath ?? "");
      if (["ack", "cancel"].includes(args.action)) argv.push(args.id ?? "");
      if (args.action === "status" && args.filter) argv.push(args.filter);
      if (args.action === "deadline") argv.push(args.id ?? "", args.revision ?? "", String(args.at));
      if (args.action === "resume" && args.quotaVerified) argv.push("--quota-verified");
      let result;
      try {
        result = await invoke(scope, argv, { present: true });
      } catch { throw new Error("Eyes operation refused; inspect ace-watch eyes status and its existing owner"); }
      return { content: [{ type: "text", text: result.text }], details: {
        ...result.summary,
        sourceHealth: { ok: Object.values(result.sources ?? {}).filter(row => row.status === "ok").length,
          degraded: Object.values(result.sources ?? {}).filter(row => row.status !== "ok").length },
        ...(result.processing ? { processing: result.processing } : {}),
      } };
    },
  });
}
