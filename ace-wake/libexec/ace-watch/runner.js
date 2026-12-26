import fs from "node:fs";
import { execFileSync } from "node:child_process";
import { createWatchPort, nodeWatchFactory, nodeStatFn } from "./wake/watch-subscription.js";
import { armPendingAskWatches, requestsDirFor } from "./wake/ask-bridge.js";

const config = JSON.parse(process.argv[2]);
const parentPid = process.ppid;
const prefix = [...config.cli.slice(1), "--actor", config.actor, "--target", config.target, "--json", "--defer-confirm"];
if (config.deferDelivery) prefix.push("--defer-delivery");
if (config.changesOnly) prefix.push("--changes-only");
let stopping = false, lastEyes = 0, lastFlush = 0, lastAsk = 0;
const errors = new Map();
const watches = new Map();
const signatureOf = ({ baseline, error, ...definition }) => JSON.stringify(definition);
const port = createWatchPort({ watchFactory: nodeWatchFactory, statFn: nodeStatFn, baseDir: config.cwd,
  onDeactivate: () => {} });

function read() { return JSON.parse(fs.readFileSync(config.path, "utf8")); }
function call(args, input) {
  const out = execFileSync(config.cli[0], [...prefix, ...args], {
    cwd: config.cwd, encoding: "utf8", maxBuffer: 16 * 1024 * 1024, timeout: 130000,
    input, stdio: [input === undefined ? "ignore" : "pipe", "pipe", "pipe"],
  });
  return JSON.parse(out);
}
function emit(result) {
  if (!result.events?.length) return;
  // Confirm only after the OS accepts the complete output. Async stdout.write
  // can report EPIPE after a premature confirmation has already cleared work.
  const bytes = Buffer.from(config.json ? JSON.stringify(result) + "\n" : result.text + "\n");
  for (let offset = 0; offset < bytes.length;) offset += fs.writeSync(1, bytes, offset, bytes.length - offset);
  if (config.target === "terminal") {
    for (const event of result.events) call(["delivery", "confirm", event.id]);
    call(["delivery", "settle"]);
  }
}
function error(key, message) {
  if (errors.get(key) === message) return;
  errors.set(key, message);
  process.stderr.write(`ace-watch ${key}: ${message}; inspect ace-watch status\n`);
}
function guarded(key, action) {
  try { const result = action(); errors.delete(key); return result; }
  catch { error(key, "operation unavailable or refused by its owner"); }
}
function notify(definition, delta) {
  const safe = definition.redact ? delta.map(({ excerpt, ...reference }) => reference) : delta;
  const result = guarded(`watch:${definition.name}`, () => call(["watch", "notify", definition.name,
    "--revision", definition.generation ?? "", "--delta-stdin"], JSON.stringify(safe)));
  if (!result) return { delivered: false, reason: "rejected" };
  emit(result);
  return { delivered: true };
}
function reconcile() {
  if (stopping) return;
  if (process.ppid !== parentPid) { stop(); return; }
  const state = read();
  const definitions = state.subscriptions?.watches ?? [];
  for (const [name, signature] of watches) {
    const next = definitions.find(row => row.name === name);
    if (!next || signatureOf(next) !== signature) { port.stop(name); watches.delete(name); }
  }
  for (const definition of definitions) {
    if (watches.has(definition.name)) {
      const failed = port.errorOf(definition.name);
      if (failed && definition.error !== failed)
        guarded(`watch:${definition.name}`, () => emit(call(["watch", "fail", definition.name,
          "--revision", definition.generation ?? "", "--message", failed])));
      continue;
    }
    if (definition.error) { watches.set(definition.name, signatureOf(definition)); continue; }
    guarded(`watch:${definition.name}`, () => {
      try { port.start(definition, (_def, delta) => notify(definition, delta)); }
      catch (error) { port.fail(definition.name, String(error.message ?? "watch unavailable")); }
      watches.set(definition.name, signatureOf(definition));
    });
  }
  if (Date.now() - lastAsk >= 1000) guarded("ask", () => {
    lastAsk = Date.now();
    return armPendingAskWatches({ requestsDir: requestsDirFor(config.cwd), registry: {
    list: () => [...(read().subscriptions?.watches ?? [])],
    addWatch: (definition) => call(["watch", "add", definition.name, "--path", definition.path,
      "--message", definition.message, ...(definition.redact ? ["--redact"] : [])]),
  } }); });
  for (const loop of state.subscriptions?.loops ?? []) {
    if (Date.now() - loop.lastTick >= loop.intervalSeconds * 1000)
      guarded(`loop:${loop.name}`, () => emit(call(["loop", "tick", loop.name])));
  }
  if (state.eyes?.enabled && !state.eyes.retired && !state.eyes.breaker &&
      Date.now() - lastEyes >= state.eyes.config.intervalSeconds * 1000) {
    lastEyes = Date.now();
    guarded("eyes", () => emit(call(["eyes", "observe", "--scheduled"])));
  }
  if (!config.deferDelivery && Object.keys(state.subscriptions?.pending ?? {}).length)
    guarded("delivery", () => emit(call(["delivery", "drain"])));
  if (Date.now() - lastFlush >= 1000) { lastFlush = Date.now(); port.flushDirty(notify); }
}
const timer = setInterval(() => guarded("runner", reconcile), 250);
function stop() {
  if (stopping) return;
  stopping = true; clearInterval(timer); port.stopAll(); process.exitCode = 0;
  process.stdin.pause();
}
for (const signal of ["SIGINT", "SIGTERM"]) process.on(signal, stop);
if (config.attached) { process.stdin.on("end", stop); process.stdin.resume(); }
for (const loop of read().subscriptions?.loops ?? []) guarded(`loop:${loop.name}`, () => call(["loop", "reset", loop.name]));
guarded("runner", reconcile);
