import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { createHash, randomUUID } from "node:crypto";
import { Eyes } from "./wake/eyes.js";
import { clip, boundText, renderStatus, renderWake, renderProcessing,
  statusPresentation, wakePresentation, processingPresentation } from "./wake/eyes-digest.js";
import { requireName, requireInterval, requireMessage } from "./wake/wake-registry.js";
import { nodeStatFn, createWatchPort, nodeWatchFactory, updateWatchBaseline } from "./wake/watch-subscription.js";
import { boundMessage } from "./wake/types.js";
import { parseWakeCommand, tokenize } from "./wake/wake-command-parser.js";
import { observeHitl, processReports } from "./sources.js";

const output = (frame) => process.stdout.write(JSON.stringify(frame) + "\n");
const digest = (value) => createHash("sha256").update(JSON.stringify(value)).digest("hex");
const pairs = (object) => Object.entries(object ?? {});

// Only current observations may make inherited work actionable. In
// particular, an ACKed owner can still have an unconsumed worker report.
// Store exact identities in the acquisition evidence, never assignment data.
function commissionedRevisions({ events, sources }) {
  if (sources?.overseer_tasks && sources.overseer_tasks.status !== "ok") return {};
  const actionable = events.filter(row =>
    (row.type === "overseer-task" && row.commission_active === true) ||
    (row.type === "report" && row.commission_report === true));
  return Object.fromEntries(actionable.map(row => [row.key, row.revision]));
}

export async function command(request, checkpoint = () => {}, ports = {}) {
  const { actor, cwd, path: statePath, options: o, input } = request;
  let args = request.args;
  const now = ports.now ?? Date.now;
  if (o.command_string !== undefined) {
    if (["loop", "watch"].includes(args[0])) {
      const parsed = parseWakeCommand(args[0], o.command_string);
      args = [args[0], parsed.subcommand, ...(parsed.name ? [parsed.name] : [])];
      Object.assign(o, parsed.flags, { message: parsed.message });
      if (o.interval !== undefined) o.interval = Number(o.interval);
    } else if (args[0] === "eyes") {
      args = ["eyes", ...tokenize(o.command_string).map(token => token.text)];
      if (args[1] === "start") { o.config = args[2]; args = ["eyes", "start"]; }
      if (args[1] === "resume" && args[2] === "quota-verified") { o.quota_verified = true; args = ["eyes", "resume"]; }
    } else throw new Error("Command-string requires loop, watch or eyes");
  }
  const state = structuredClone(request.snapshot ?? { schema: "ace.wake.actor/v1", actor, cwd,
    subscriptions: { loops: [], watches: [], pending: {} }, targets: {} });
  state.subscriptions ??= { loops: [], watches: [], pending: {} };
  state.subscriptions.pending ??= {};
  state.targets ??= {};
  if (typeof o.target !== "string" || !/^[a-zA-Z0-9][a-zA-Z0-9:_-]{0,99}$/.test(o.target)) throw new Error("Invalid delivery target");
  const existingTarget = Object.hasOwn(state.targets, o.target) ? state.targets[o.target] : undefined;
  if (!existingTarget && Object.keys(state.targets).length >= 32) throw new Error("Too many delivery targets; detach a retired target");
  const target = existingTarget ?? { ready: o.target === "terminal", queueReady: o.target === "terminal", suspended: false,
    status: "accepted", sent: [], lastDelivery: [], presented: [], notifications: {} };
  // Freeze the inherited queue before the first acquisition, never at
  // readiness. Rebinding the same session cannot hide a change observed
  // during its first turn. This is neither delivery nor ACK authority.
  const changesOnly = o.changes_only && o.target.startsWith("pi:") && !o.defer_delivery;
  function captureBaseline() {
    if (changesOnly) target.baseline ??= Object.fromEntries(pairs(state.eyes?.pending).map(([key, row]) => [key, row.revision]));
  }
  const events = [];
  const save = () => {
    state.targets = { ...state.targets, [o.target]: target };
    checkpoint(structuredClone(state));
  };
  let acquiring = false, acquisitionError;
  const eyes = new Eyes({ snapshot: state.eyes,
    now,
    save: (snapshot) => { state.eyes = snapshot; save(); },
    observe: async (config) => {
      try { return await (ports.observe ?? observeHitl)(cwd, config); }
      catch { acquisitionError = true; throw new Error("Observation owner unavailable"); }
    },
    onObserved: (result) => {
      state.observerEvidence = { observedAt: now(), sources: result.sources };
      if (changesOnly) state.observerEvidence.commissioned = {target: o.target, revisions: commissionedRevisions(result)};
    },
    selectDelivery: rows => {
      if (!changesOnly) return rows;
      // An ACKed or settled observation can leave a different pending
      // revision untouched. Only retire baselines after reconciliation.
      for (const [key, revision] of pairs(target.baseline)) {
        if (eyes.s.pending[key]?.revision !== revision) delete target.baseline[key];
      }
      // This hint grants no authority. The owner validates every operation.
      const evidence = state.observerEvidence?.commissioned;
      const priority = [], changes = [];
      for (const entry of rows) {
        const [key, row] = entry;
        if (evidence?.target === o.target && evidence.revisions[key] === row.revision) priority.push(entry);
        else if (target.baseline?.[key] !== row.revision) changes.push(entry);
      }
      return priority.concat(changes);
    },
    onObservationUnavailable: () => { state.observerEvidence = { observedAt: null, sources: {} }; },
    canDeliver: () => !o.defer_delivery && !acquiring && target.ready && !target.suspended && target.status === "accepted",
    deliveryStatus: () => target.status,
    consumeTerminal: receipt => {
      if (o.defer_delivery || target.status !== "accepted" || !Object.hasOwn(target.terminal ?? {}, receipt)) return false;
      const expires = target.terminal[receipt];
      return expires > now();
    },
    deliver: async (batch, eligibleCount) => {
      const count = changesOnly ? eligibleCount : Object.keys(eyes.s.pending).length;
      const omitted = Math.max(0, count - batch.length);
      const id = randomUUID();
      const text = renderWake(batch, omitted);
      const shown = wakePresentation(batch, omitted);
      // Submission is uncertain until the target confirms consumption. The
      // terminal acknowledges successful output in the CLI owner, not here.
      target.status = "waiting";
      target.attempt = { id, revisions: batch.map(([key, value]) => [key, value.revision]), shown };
      save();
      // Only visible rows can prove that Pi received an event. Omitted
      // entries stay eligible for their full direct HITL prompt.
      const receipts = shown.map(({ key }) => eyes.s.pending[key].terminalReceipt).filter(Boolean);
      events.push({ id, kind: "eyes", text: cliText(text),
        ...(o.target.startsWith("pi:") && receipts.length ? { receipts } : {}) });
      return true;
    },
  });
  eyes.sent = new Map(target.sent);
  eyes.lastDelivery = new Map(target.lastDelivery);
  eyes.presented = new Map(target.presented);
  eyes.inflight = eyes.sent.size > 0;
  const persist = () => {
    state.eyes = structuredClone(eyes.s);
    target.sent = [...eyes.sent]; target.lastDelivery = [...eyes.lastDelivery]; target.presented = [...eyes.presented];
    save();
  };
  const arity = (n) => { if (args.length !== n) throw new Error("Invalid arguments; use ace-watch --help"); };
  const snapshot = () => ({ summary: eyes.summary(), sources: state.observerEvidence?.sources,
    pending: pairs(eyes.s.pending), deadlines: Object.keys(eyes.s.deadlines).length });
  const present = () => { if (o.present) { eyes.markPresented(statusPresentation(snapshot(), { filter: args[2] })); persist(); } };
  const cliText = (text) => o.target === "terminal" ? boundText(text
    .replaceAll("ace_eyes action process-reports", "ace-watch eyes process-reports")
    .replaceAll("ace_eyes action status", "ace-watch eyes status")
    .replaceAll(/ace_eyes action ack id ([^\s;]+)/g, "ace-watch eyes status --json, then ace-watch eyes ack $1 --revision TOKEN")) : text;
  let text = "", extra = {};

  async function observe(scheduled = false) {
    if (!eyes.s.enabled) throw new Error("Eyes is not configured; run ace-watch eyes start --config PATH");
    await eyes.tick({ scheduled });
    persist();
    if (eyes.s.observationUnavailable || acquisitionError)
      throw new Error(`Observation unavailable; inspect ace-overseer observe --owner ${eyes.s.config.recipient} --scope ${eyes.s.config.scope}, then ace-watch eyes status`);
  }

  function drainNotifications() {
    if (o.defer_delivery || !(target.queueReady ?? target.ready) || target.suspended || target.status !== "accepted") return;
    const batch = pairs(state.subscriptions.pending).filter(([key, row]) => target.notifications[key] !== row.revision).slice(0, 1);
    if (!batch.length) return;
    const [key, row] = batch[0], id = randomUUID();
    target.notifications[key] = row.revision;
    target.attempt = { id, notifications: [[key, row.revision]] };
    target.status = "waiting";
    events.push({ id, kind: row.kind, text: boundMessage(`[ace-wake ${key}] ${row.message}`) });
    persist();
  }

  function releaseAttempt() {
    for (const [key, revision] of target.attempt?.revisions ?? []) {
      if (eyes.sent.get(key) === revision) eyes.sent.delete(key);
      if (eyes.lastDelivery.get(key) === revision) eyes.lastDelivery.delete(key);
    }
    for (const [key, revision] of target.attempt?.notifications ?? []) {
      if (target.notifications[key] === revision) delete target.notifications[key];
    }
    eyes.inflight = eyes.sent.size > 0;
    target.status = "accepted";
    delete target.attempt;
  }

  switch (args[0]) {
    case "status": {
      arity(1);
      const lines = [`actor ${actor} · ${clip(statePath, 200)}`,
        `runner ${state.runner ? (request.runner_live === true ? "active" : "not live; restart ace-watch run") : "stopped"}`,
        `subscriptions ${state.subscriptions.watches.length} watches (${state.subscriptions.watches.filter(row => row.error).length} failed), ${state.subscriptions.loops.length} loops; inspect watch list / loop list`,
        ...(target.status !== "accepted" ? [`delivery ${o.target} ${target.status}; reconcile its receipt before retry`] : []),
        ...cliText(renderStatus(snapshot())).split("\n")];
      text = boundText((lines.length > 10 ? [...lines.slice(0, 9), "(more Eyes rows: ace-watch eyes status)"] : lines).join("\n"));
      extra.subscriptions = state.subscriptions;
      extra.runner = state.runner ? { ...state.runner, active: request.runner_live === true } : null; break;
    }
    case "state":
      arity(2);
      if (args[1] !== "import") throw new Error("Unknown state operation");
      if (!request.snapshot) {
        if (input?.eyes) {
          if (input.eyes.ownerCwd && input.eyes.ownerCwd !== cwd) throw new Error("Legacy snapshot belongs to another project");
          const imported = new Eyes({ snapshot: input.eyes, save: () => {}, observe: async () => {}, deliver: async () => false });
          state.eyes = imported.s;
        }
        if (input?.subscriptions) {
          for (const kind of ["loops", "watches"]) {
            if (!Array.isArray(input.subscriptions[kind])) throw new Error("Invalid legacy subscriptions");
          }
          state.subscriptions = { ...input.subscriptions, pending: {} };
          for (const row of [...state.subscriptions.loops, ...state.subscriptions.watches]) {
            requireName(row.name, row.kind); requireMessage(row.message);
            row.generation = randomUUID();
            if (row.kind === "loop") { requireInterval(row.intervalSeconds); row.lastTick = now(); }
          }
        }
        state.importedFrom = clip(input?.session ?? "manual", 100);
      }
      captureBaseline();
      if (!request.snapshot || changesOnly) save();
      text = "actor state ready; existing state was not overwritten"; break;
    case "eyes":
      switch (args[1]) {
        case "start":
          arity(2);
          if (!o.config) throw new Error("Eyes start requires --config PATH");
          captureBaseline();
          acquiring = true; eyes.start(JSON.parse(fs.readFileSync(o.config, "utf8"))); await observe();
          present(); text = cliText(renderStatus(snapshot())); break;
        case "observe":
          arity(2); acquiring = o.present === true; await observe(o.scheduled === true);
          if (o.present) { present(); text = cliText(renderStatus(snapshot())); }
          break;
        case "status":
          if (args.length > 3) throw new Error("Status accepts one optional filter");
          present(); text = cliText(renderStatus(snapshot(), { filter: args[2] })); break;
        case "ack": {
          arity(3);
          // Human ACK supplies the exact observed token. Model ACK uses only
          // that model target's presentation, never a terminal's status.
          let entry;
          if (o.target === "terminal") {
            if (!o.revision) throw new Error("ACK requires --revision from ace-watch eyes status --json");
            const candidates = pairs(eyes.s.pending).filter(([, row]) => row.ref === args[2] || `${row.kind}:${row.ref}` === args[2]);
            if (candidates.length !== 1) throw new Error("Unknown or ambiguous ACK id; inspect ace-watch eyes status");
            const [key, row] = candidates[0];
            if (row.revision !== o.revision) throw new Error("ACK revision changed; newer work retained, inspect ace-watch eyes status --json");
            entry = eyes.ackByRef(args[2], { presentationRequired: false });
          } else entry = eyes.ackByRef(args[2]);
          persist(); text = `acknowledged ${clip(entry.ref, 64)}${entry.stale ? "; newer revision remains pending" : ""}`; break;
        }
        case "process-reports": {
          arity(2);
          const evidence = state.observerEvidence, config = eyes.s.config;
          const cadence = Math.ceil(3600000 / (config.maxObservationsPerHour * config.intervalSeconds * 1000)) * config.intervalSeconds * 1000;
          if (!eyes.s.enabled || eyes.s.breaker || eyes.s.observationUnavailable || !evidence?.observedAt ||
              now() - evidence.observedAt > cadence + config.timeoutMs ||
              !Object.keys(evidence.sources ?? {}).length || Object.values(evidence.sources).some(row => row.status !== "ok"))
            throw new Error("Report processing blocked: observation unavailable, degraded or stale; run ace-watch eyes observe");
          let receipt;
          try { receipt = await (ports.processReports ?? processReports)(cwd, config); }
          catch { throw new Error("Report owner failed; retained work requires ace-overseer process-reports reconciliation"); }
          for (const row of receipt.outcomes) {
            if (row.acknowledge === true && row.accepted === true && row.cleanup === "complete" &&
                (eyes.s.pending[row.key]?.revision === row.revision || eyes.sent.get(row.key) === row.revision)) eyes.ack(row.key, row.revision);
          }
          const pendingAfter = Object.keys(eyes.s.pending).length;
          if (o.present) eyes.markReceiptPresented(processingPresentation(receipt, pendingAfter));
          persist(); text = renderProcessing(receipt, pendingAfter);
          extra.processing = { counts: Object.fromEntries(["success", "needs_answer", "error", "duplicate", "unmatched"]
            .map(name => [name, Number.isSafeInteger(receipt.counts?.[name]) ? receipt.counts[name] : 0])),
            acknowledged: receipt.outcomes.filter(row => row.acknowledge && row.accepted && row.cleanup === "complete").length };
          break;
        }
        case "deadline": arity(5); eyes.deadline(args[2], Number(args[4]), args[3]); persist(); text = `deadline ${args[2]} registered`; break;
        case "cancel": arity(3); eyes.cancelDeadline(args[2]); persist(); text = `deadline ${args[2]} cancelled`; break;
        case "resume":
          arity(2); if (!o.quota_verified) throw new Error("Explicit owner verification required: --quota-verified");
          if (target.status !== "accepted") releaseAttempt();
          // Only the exact outstanding attempt is eligible for replay. The
          // inherited breaker must not release another target's confirmed wake.
          if (eyes.s.breaker?.reason === "notification-unconfirmed") eyes.lastDelivery.clear();
          acquiring = o.present === true;
          await eyes.resume();
          if (!o.present) drainNotifications();
          present(); persist();
          if (!events.length) text = cliText(renderStatus(snapshot()));
          break;
        case "retire": arity(2); eyes.retire(); persist(); text = "eyes retired; unresolved work retained"; break;
        default: throw new Error("Unknown Eyes command; use ace-watch --help");
      }
      break;
    case "loop":
    case "watch": {
      const kind = args[0], list = kind === "loop" ? state.subscriptions.loops : state.subscriptions.watches;
      const name = args[2], key = `${kind}:${name}`;
      const index = list.findIndex(row => row.name === name);
      switch (args[1]) {
        case "list": arity(2); text = list.map(row => `${row.name} · ${kind === "loop" ? `${row.intervalSeconds}s` : row.path}${row.error ? ` · ERROR ${row.error}` : ""}`).join("\n") || `no ${kind === "loop" ? "loops" : "watches"} configured`; break;
        case "add": {
          arity(3); requireName(name, kind);
          if (index >= 0) throw new Error(`Duplicate ${kind}; remove it before re-adding`);
          const definition = { kind, name, message: requireMessage(o.message) };
          definition.generation = randomUUID();
          if (kind === "loop") { definition.intervalSeconds = requireInterval(o.interval); definition.lastTick = now(); }
          else {
            if (!o.path) throw new Error("Watch requires --path");
            const port = createWatchPort({ watchFactory: nodeWatchFactory, statFn: nodeStatFn, baseDir: cwd });
            try {
              definition.path = port.start({ ...definition, path: o.path }, () => ({ delivered: false }));
              definition.baseline = port.baseline(name);
            }
            finally { port.stopAll(); }
            if (o.redact) definition.redact = true;
          }
          list.push(definition); persist(); text = `${kind} ${name} added`; break;
        }
        case "remove":
          arity(3); if (index < 0) throw new Error(`Unknown ${kind}: ${name}`);
          list.splice(index, 1); delete state.subscriptions.pending[key];
          for (const channel of Object.values(state.targets)) delete channel.notifications?.[key];
          persist(); text = `${kind} ${name} removed`; break;
        case "tick":
          arity(3); if (kind !== "loop" || index < 0) throw new Error("Unknown timer");
          if (now() - list[index].lastTick >= list[index].intervalSeconds * 1000) {
            list[index].lastTick = now();
            state.subscriptions.pending[key] ??= { kind, revision: randomUUID(), message: list[index].message };
            persist(); drainNotifications();
          }
          break;
        case "reset":
          arity(3); if (kind !== "loop" || index < 0) throw new Error("Unknown timer");
          list[index].lastTick = now(); persist(); break;
        case "notify": {
          arity(3); if (kind !== "watch" || index < 0) throw new Error("Unknown watch");
          if (o.revision && o.revision !== list[index].generation) throw new Error("Watch was removed or replaced; stale change refused");
          const delta = o.delta_stdin ? input : JSON.parse(o.delta ?? "null");
          if (!Array.isArray(delta) || delta.length > 2000) throw new Error("Invalid watch delta");
          const safe = delta.map(row => {
            if (typeof row.path !== "string" || !["created", "modified", "deleted"].includes(row.kind)) throw new Error("Invalid watch change");
            const { excerpt, ...reference } = row;
            return list[index].redact ? reference : { ...reference, ...(excerpt === undefined ? {} : { excerpt: clip(excerpt, 200) }) };
          });
          list[index].baseline = updateWatchBaseline(list[index].baseline, safe);
          const lines = [clip(list[index].message, 160), ...safe.slice(0, 7).map(row =>
            `${clip(row.path, 140)} ${row.kind}${row.excerpt ? ` — ${row.excerpt}` : ""}`)];
          if (safe.length > 7) lines.push(`(+${safe.length - 7} more changed paths; inspect the watched owner)`);
          state.subscriptions.pending[key] = { kind, revision: digest(safe), message: boundText(lines.join("\n")) };
          persist(); drainNotifications(); break;
        }
        case "fail":
          arity(3); if (kind !== "watch" || index < 0 || !o.message) throw new Error("Watch failure requires a known watch and --message");
          if (o.revision && o.revision !== list[index].generation) throw new Error("Watch was replaced; stale failure refused");
          list[index].error = clip(o.message, 160);
          state.subscriptions.pending[key] = {kind:"watch",revision:digest([name,list[index].error]),
            message:`watch ${name} unavailable: ${list[index].error}; owner ace-watch, inspect watch list and remove/re-add after repair`};
          persist(); drainNotifications(); break;
        default: throw new Error("Unknown subscription command; use ace-watch --help");
      }
      extra.subscriptions = state.subscriptions; break;
    }
    case "delivery":
      switch (args[1]) {
        case "busy":
        case "ready":
          arity(2);
          if (o.pid && !request.process) throw new Error("Delivery owner process is not live");
          if (request.process && JSON.stringify(target.process) !== JSON.stringify(request.process)) {
            eyes.presented.clear();
          }
          target.ready = target.queueReady = args[1] === "ready";
          target.process = request.process ?? target.process; persist(); break;
        case "active": arity(2); target.ready = false; target.queueReady = true; persist(); break;
        case "suspend": arity(2); target.suspended = true; persist(); break;
        case "uncertain": arity(2); target.status = "uncertain"; persist(); break;
        case "confirm":
          arity(3); if (target.attempt?.id !== args[2]) throw new Error("Delivery confirmation does not match the outstanding attempt");
          eyes.markPresented(target.attempt.shown);
          target.status = "accepted"; delete target.attempt; persist(); break;
        case "reject":
          arity(3); if (target.attempt?.id !== args[2]) throw new Error("Rejection does not match the outstanding attempt");
          releaseAttempt(); persist(); break;
        case "settle-busy":
        case "receipt":
        case "settle": {
          const receipts = args.slice(2);
          if (receipts.length > 0 && (!o.target.startsWith("pi:") || receipts.length > 32 ||
              !receipts.every(value => typeof value === "string" && /^[a-f0-9]{64}$/.test(value))))
            throw new Error("Invalid terminal settlement");
          if (args[1] === "receipt") {
            if (!receipts.length) throw new Error("Receipt required");
            text = receipts.some(value => target.terminal?.[value] > now()) ? "settled" : "unknown";
            break;
          }
          if (receipts.length) {
            // Direct delivery can finish before the first observation. Keep
            // bounded, successful presentations for late replays in either order.
            target.terminal = Object.fromEntries([...pairs(target.terminal).filter(([, expires]) => expires > now()),
              ...receipts.map(receipt => [receipt, now() + 3600000])].slice(-32));
          }
          if (args[1] === "settle-busy") {
            target.ready = target.queueReady = target.suspended = false; persist(); break;
          }
          target.ready = true; target.queueReady = true; target.suspended = false;
          // No settlement can turn an unconfirmed submission into acceptance.
          if (!o.defer_delivery && target.status === "accepted") {
            for (const [key, revision] of pairs(target.notifications)) {
              if (state.subscriptions.pending[key]?.revision === revision) delete state.subscriptions.pending[key];
            }
          }
          persist(); break;
        }
        case "drain": arity(2); drainNotifications(); break;
        case "quota": arity(2); eyes.quota(o.message); persist(); break;
        case "detach": arity(2); delete state.targets[o.target]; checkpoint(state); break;
        default: throw new Error("Unknown delivery operation; use ace-watch --help");
      }
      break;
    default: throw new Error("Unknown command; use ace-watch --help");
  }
  if (events.length) {
    persist();
    if (!text) text = events.map(row => row.text).join("\n");
  }
  return { schema: "ace.watch.result/v1", actor, state_path: statePath, text, events,
    binding: target.process ?? null,
    delivery: {target:o.target,status:target.status,ready:target.ready,queue_ready:target.queueReady ?? target.ready,
      suspended:target.suspended,attempt_id:target.attempt?.id ?? null},
    summary: eyes.summary(), sources: state.observerEvidence?.sources ?? {},
    ...(o.json ? { pending: pairs(eyes.s.pending).map(([key, row]) => ({ key, ...row })) } : {}), ...extra };
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  process.stdin.setEncoding("utf8");
  let raw = "";
  for await (const chunk of process.stdin) {
    raw += chunk;
    if (raw.length > 16 * 1024 * 1024) throw new Error("Wake request too large");
  }
  try { output({ result: await command(JSON.parse(raw), snapshot => output({ checkpoint: snapshot })) }); }
  catch (error) { output({ error: clip(error.message, 300) }); process.exitCode = 1; }
}
