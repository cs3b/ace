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
  const firstPrompt = env.ACE_OVERSEER_FIRST_PROMPT;
  let initializedSession;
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
    if (scope !== current || scope.starting) return;
    const mode = busy(scope) ? (scope.running && !queueBusy(scope) ? "active" : "busy") : "ready";
    if (scope.lastReadiness === mode) return;
    await invoke(scope, ["delivery", mode]);
    scope.lastReadiness = mode;
  }
  // Serialize competing prompts only for the same target and receipt.
  // Never wait on the CLI queue while waiting for Pi to finish a turn.
  function reserve(scope, receipt) {
    let finish;
    const settled = new Promise(resolve => { finish = resolve; });
    const claim = { receipt, settled, close(success) {
      if (scope.claims.get(receipt) !== claim) return;
      clearTimeout(timer);
      scope.claims.delete(receipt);
      finish(success);
    } };
    // A cancelled preflight can produce neither consumption nor settlement.
    // Unknown delivery always permits retry.
    const timer = setTimeout(() => claim.close(false), 130000);
    timer.unref?.();
    scope.claims.set(receipt, claim);
    return claim;
  }
  async function alreadySettled(scope, receipts) {
    if (!receipts.length) return false;
    try { return (await invoke(scope, ["delivery", "receipt", ...receipts])).text === "settled"; }
    catch { return false; }
  }
  async function deliver(scope, result) {
    for (const event of result.events ?? []) {
      const receipts = event.kind === "eyes" ? [...new Set(event.receipts ?? [])] : [];
      // A runner frame can arrive after a direct settlement. Reject the
      // whole stale batch so the owner can recompute its unhandled delta.
      if (scope !== current || scope.starting || receipts.some(value => scope.claims.has(value)) ||
          await alreadySettled(scope, receipts) || scope !== current ||
          receipts.some(value => scope.claims.has(value)) ||
          (event.kind === "eyes" ? busy(scope) : queueBusy(scope))) {
        await invoke(scope, ["delivery", "reject", event.id]); await readiness(scope); continue;
      }
      const claims = receipts.map(value => reserve(scope, value));
      scope.attempts.set(event.text, { id: event.id, claims });
      try {
        const accepted = await pi.sendUserMessage(event.text, { deliverAs: "followUp" });
        if (accepted === false) {
          scope.attempts.delete(event.text);
          claims.forEach(claim => claim.close(false));
          await invoke(scope, ["delivery", "reject", event.id]);
        }
      } catch {
        scope.attempts.delete(event.text);
        claims.forEach(claim => claim.close(false));
        await invoke(scope, ["delivery", "uncertain"]);
        notify(scope.ctx, "Wake delivery uncertain; inspect ace-watch eyes status and reconcile before resume", "error");
      }
    }
  }
  async function stop(scope) {
    if (!scope) return;
    clearInterval(scope.readinessTimer);
    for (const claim of scope.claims.values()) claim.close(false);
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
    const scope = { ctx, actor, session, starting: !!firstPrompt && initializedSession !== session,
      target: `pi:${session}`, operator: `operator:${session}`,
      queue: Promise.resolve(), attempts: new Map(), running: false, compacting: false,
      claims: new Map(), terminalInputs: [], consumed: [], completed: false };
    current = scope;
    const branch = ctx.sessionManager.getBranch();
    const legacy = kind => [...branch].reverse().find(entry => entry.type === "custom" && entry.customType === kind)?.data;
    await invoke(scope, ["state", "import"], { input: {session, eyes: legacy("ace-wake-eyes"), subscriptions: legacy("ace-wake")} });
    // Bind without a ready window. Observation can run before Herdr sends
    // the managed prompt, but neither a wake nor a follow-up may start Pi.
    const bound = await invoke(scope, ["delivery", "busy", "--pid", String(process.pid)]);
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
    const receipt = sha(token + ":" + text);
    if (event.images?.length) return { action: "transform", text };
    while (scope.claims.has(receipt)) {
      if (await scope.claims.get(receipt).settled) return { action: "handled" };
    }
    if (scope !== current) return { action: "transform", text };
    const claim = reserve(scope, receipt);
    if (await alreadySettled(scope, [receipt])) {
      claim.close(true);
      return { action: "handled" };
    }
    scope.terminalInputs.push({ body: sha(text), claim });
    if (scope.terminalInputs.length > 32) scope.terminalInputs.shift().claim.close(false);
    return { action: "transform", text };
  });
  pi.on("agent_settled", async event => {
    const scope = current; if (!scope) return;
    const claims = scope.consumed;
    const initialized = scope.starting && scope.promptSucceeded && scope.completed && !event.aborted;
    scope.promptConsumed = scope.promptSucceeded = false;
    const receipts = scope.completed && !event.aborted ? claims
      .filter(claim => scope.claims.get(claim.receipt) === claim).slice(-32).map(claim => claim.receipt) : [];
    scope.terminalInputs.forEach(row => row.claim.close(false));
    scope.terminalInputs = []; scope.consumed = []; scope.completed = false;
    scope.running = false;
    // Record direct receipts while held. Only readiness may open the target
    // after successful initialization, once Pi actually becomes idle.
    const action = scope.starting ? "settle-busy" : "settle";
    try {
      if (!scope.starting || initialized || receipts.length) await invoke(scope, ["delivery", action, ...receipts]);
      claims.forEach(claim => claim.close(receipts.includes(claim.receipt)));
    } catch (error) {
      claims.forEach(claim => claim.close(false));
      if (!receipts.length || scope.starting) throw error;
      await invoke(scope, ["delivery", "settle"]);
      notify(scope.ctx, "HITL receipt refused; Eyes may repeat this notification", "warning");
    }
    if (initialized && scope === current) {
      initializedSession = scope.session;
      scope.starting = false;
    }
    scope.lastReadiness = undefined; await readiness(scope);
  });
  pi.on("message_start", async event => {
    const scope = current; if (!scope || event.message?.role !== "user") return;
    const content = event.message.content;
    const text = typeof content === "string" ? content : (content ?? []).filter(row => row.type === "text").map(row => row.text).join("");
    scope.completed = false;
    if (scope.starting) scope.promptConsumed = text === firstPrompt &&
      (typeof content === "string" || (content.length === 1 && content[0].type === "text"));
    if (scope.terminalInputs.length) {
      const body = sha(text);
      const index = scope.terminalInputs.findIndex(row => row.body === body);
      if (index >= 0) scope.consumed.push(scope.terminalInputs.splice(index, 1)[0].claim);
    }
    const attempt = scope.attempts.get(text);
    if (attempt) {
      scope.attempts.delete(text);
      try {
        await invoke(scope, ["delivery", "confirm", attempt.id]);
        scope.consumed.push(...attempt.claims);
      } catch (error) {
        attempt.claims.forEach(claim => claim.close(false));
        throw error;
      }
    }
  });
  pi.on("session_before_compact", async event => {
    if (event.reason === "manual" && current) { current.compacting = true; await invoke(current, ["delivery", "suspend"]); }
  });
  for (const event of ["session_compact", "session_compact_failed"]) pi.on(event, async () => {
    const scope = current;
    if (!scope) return;
    scope.compacting = false;
    if (scope.starting) return;
    await invoke(scope, ["delivery", "settle"]);
    scope.lastReadiness = undefined; await readiness(scope);
  });
  pi.on("message_end", async event => {
    if (current && event.message?.role === "assistant") {
      current.completed = event.message.stopReason === "stop";
      // Pi drains queued turns before a shared agent_settled. Remember the
      // exact prompt's own successful response across later user messages.
      if (current.promptConsumed && current.completed) current.promptSucceeded = true;
    }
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
  // Presentation only. The installed manager socket enforces the restriction.
  const reportsOnly = env.ACE_EYES_REPORTS_ONLY === "1";
  const actions = reportsOnly ? ["observe", "status", "process-reports"]
    : ["start", "observe", "status", "ack", "process-reports", "deadline", "cancel", "resume", "retire"];
  pi.registerTool?.({ name: "ace_eyes", label: "Eyes observation",
    description: reportsOnly
      ? "Observe or filter Eyes status. Only authorized report processing can acknowledge completed reports. Leave other entries pending."
      : "Operate the installed ace-watch Eyes owner. Status is compact. ACK uses only revisions presented to this model session. Observation starts no model.",
    parameters: { type: "object", properties: {
      action: { type: "string", enum: actions }, filter: { type: "string" },
      ...(!reportsOnly && {
        configPath: { type: "string" }, id: { type: "string" },
        revision: { type: "string" }, at: { type: "integer" }, quotaVerified: { type: "boolean" },
      }),
    }, required: ["action"], additionalProperties: false },
    execute: async (_id, args, _signal, _onUpdate, ctx) => {
      if (reportsOnly && !actions.includes(args.action)) throw new Error("Eyes operation refused for this manager");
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
