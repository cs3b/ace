import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { Eyes, validateConfig } from "../handbook/extensions/ace-wake/wake/eyes.js";
import { wakePresentation } from "../handbook/extensions/ace-wake/wake/eyes-digest.js";

const event = (n = "a", revision = "b") => ({ key: n.repeat(64), revision: revision.repeat(64), id: `event${n}` });
function fixture(snapshot) {
  const f = { time: 0, rows: [], sends: [], saved: snapshot, fail: false, observations: 0 };
  f.build = () => new Eyes({ snapshot: f.saved, save: (s) => { f.saved = s; }, now: () => f.time,
    observe: async () => { f.observations++; if (f.fail) throw new Error("private failure"); return { schema: "ace.hitl.observation/v1", events: f.rows }; },
    // Mirror the runtime delivery contract: the rendered prefix is presented
    // to the model exactly when the host accepts the wake.
    deliver: async (batch) => {
      f.sends.push(batch);
      const omitted = Math.max(0, Object.keys(f.eyes.s.pending).length - batch.length);
      f.eyes.markPresented(wakePresentation(batch, omitted));
      return true;
    } });
  f.eyes = f.build(); f.eyes.start({}); return f;
}
describe("event-driven eyes", () => {
  it("24 hours unchanged has zero model deliveries with bounded observation", async () => {
    const f = fixture();
    for (let i = 0; i < 2880; i++) { f.time = i * 30000; await f.eyes.tick(); }
    assert.equal(f.sends.length, 0); assert.equal(f.eyes.s.breaker, null); assert.equal(f.eyes.s.window.count, 120);
  });
  it("coalesces revisions while active without accepting on settlement", async () => {
    const f = fixture(); f.rows = [event()]; await f.eyes.tick();
    f.eyes.canDeliver = () => false;
    f.rows = [event(), event("c")]; await f.eyes.tick();
    assert.equal(f.sends.length, 1); assert.equal(Object.keys(f.saved.pending).length, 2);
    f.eyes.canDeliver = () => true;
    f.eyes.ack(event().key, event().revision); await f.eyes.tick();
    assert.equal(f.sends.length, 2); assert.equal(f.sends[1][0][0], event("c").key);
    f.eyes.ack(event("c").key, event("c").revision); await f.eyes.tick();
    assert.equal(f.sends.length, 2);
  });
  it("restart retains pending until explicit exact acknowledgement", async () => {
    const f = fixture(); f.rows = [event()]; await f.eyes.tick();
    f.eyes.dispose(); f.eyes = f.build(); await f.eyes.tick();
    assert.deepEqual(f.sends[0], f.sends[1]);
    f.eyes.ack(event().key, event().revision); f.eyes = f.build(); await f.eyes.tick();
    assert.equal(f.sends.length, 2);
  });
  it("an acknowledged confirmation can disappear and return after restart without waking again", async () => {
    const f = fixture(); f.rows = [event()]; await f.eyes.tick();
    f.eyes.ack(event().key, event().revision);
    f.rows = []; await f.eyes.tick();
    f.eyes.dispose(); f.eyes = f.build();
    f.rows = [event()]; await f.eyes.tick();
    assert.equal(f.sends.length, 1);
    assert.equal(Object.keys(f.saved.pending).length, 0);
    f.rows = [event("c")]; await f.eyes.tick();
    assert.equal(f.sends.length, 2, "a replacement session still requires confirmation");
  });
  it("new revision racing old acknowledgement is retained", async () => {
    const f = fixture(); f.rows = [event()]; await f.eyes.tick();
    f.eyes.canDeliver = () => false;
    f.rows = [event("a", "c")]; await f.eyes.tick();
    f.eyes.ack(event().key,event().revision);
    f.eyes.canDeliver = () => true;
    await f.eyes.tick();
    assert.equal(f.sends.length,2);
    assert.equal(f.saved.pending[event().key].revision, "c".repeat(64));
  });
  it("quota breaker survives restart and100 observations without model calls", async () => {
    const f = fixture(); f.rows = [event()]; f.eyes.quota("quota exceeded"); f.eyes = f.build();
    for (let i = 0; i < 100; i++) await f.eyes.tick();
    assert.equal(f.sends.length, 0); assert.equal(f.saved.breaker.reason, "quota-or-budget");
    await f.eyes.resume(); assert.equal(f.sends.length, 1);
  });
  it("observation failures retain pending and recover without a new model turn", async () => {
    const f = fixture();
    f.eyes.start({maxObservationsPerHour: 11});
    f.rows = [event()];
    f.eyes.canDeliver = () => false;
    await f.eyes.tick();
    f.fail = true;
    f.eyes = f.build();
    for (let i = 0; i < 10; i++) await f.eyes.tick();
    assert.equal(f.saved.breaker, null);
    assert.equal(f.saved.observationUnavailable, true);
    assert.equal(f.saved.pending[event().key].revision, event().revision);
    assert.equal(f.sends.length, 0);
    f.eyes = f.build();
    f.fail = false;
    await f.eyes.tick({scheduled: true});
    assert.equal(f.sends.length, 0, "a tick without acquisition cannot deliver stale pending work");
    assert.equal(f.observations, 11, "failed acquisitions consume the same persisted allowance");
    f.time = 3600000;
    await f.eyes.tick({scheduled: true});
    assert.equal(f.saved.observationUnavailable, false);
    assert.equal(f.sends.length, 1);
    f.eyes.ack(event().key, event().revision);
    await f.eyes.tick();
    assert.equal(f.sends.length, 1);
  });
  it("explicit deadline fires once and cancel/change invalidates old pending", async () => {
    const f = fixture(); f.eyes.deadline("review", 100, "head-a"); await f.eyes.tick(); assert.equal(f.sends.length,0);
    f.time=100; await f.eyes.tick(); const old=f.saved.pending["deadline:review"].revision;
    f.eyes.ack("deadline:review",old); f.eyes=f.build(); await f.eyes.tick(); assert.equal(f.sends.length,1);
    f.eyes.deadline("review",200,"head-b"); f.eyes.cancelDeadline("review"); f.time=300; await f.eyes.tick(); assert.equal(f.sends.length,1);
  });
  it("retirement prevents late observation delivery and preserves handoff evidence", async () => {
    const f=fixture(); f.rows=[event()]; await f.eyes.tick(); f.eyes.retire(); f.eyes=f.build();
    await f.eyes.tick(); assert.equal(f.sends.length,1); assert.equal(Object.keys(f.saved.pending).length,1);
    assert.throws(()=>f.eyes.start({}));
  });
});

it("rejected notification delivery opens a bounded breaker and retains exact pending", async () => {
  const f=fixture();f.rows=[event()];let attempts=0;
  f.eyes.deliver=async()=>{attempts++;return false;};
  for(let i=0;i<10;i++) await f.eyes.tick();
  assert.equal(attempts,3);assert.equal(f.saved.breaker.reason,"observation-or-delivery-failure");
  assert.equal(f.saved.pending[event().key].revision,event().revision);
});
it("retirement during in-flight observation prevents a late wake", async () => {
  const f=fixture();let finish;f.eyes.observe=()=>new Promise(resolve=>{finish=resolve;});
  const tick=f.eyes.tick();f.eyes.retire();finish({schema:"ace.hitl.observation/v1",events:[event()]});
  await tick;assert.equal(f.sends.length,0);
});

it("hourly wake allowance survives restart, keeps observing, and delivers in the next window", async () => {
  const f = fixture();
  f.eyes.start({maxWakesPerHour: 1});
  f.rows = [event()];
  await f.eyes.tick();
  f.eyes.ack(event().key, event().revision);
  f.eyes = f.build();
  f.rows = [event("a", "c")];
  await f.eyes.tick();
  assert.equal(f.sends.length, 1);
  assert.equal(f.saved.breaker, null);
  assert.equal(f.eyes.summary().wakeLimitedUntil, 3600000);

  f.time = 30000;
  f.rows = [event("a", "d")];
  await f.eyes.tick();
  assert.equal(f.observations, 3);
  assert.equal(f.sends.length, 1);
  assert.equal(f.saved.pending[event().key].revision, event("a", "d").revision);

  f.time = 3600000;
  await f.eyes.tick();
  assert.equal(f.sends.length, 2);
  assert.equal(f.sends[1][0][1].revision, event("a", "d").revision);
  f.eyes.ack(event().key, event("a", "d").revision);
  await f.eyes.tick();
  assert.equal(f.sends.length, 2);
});

it("canonical terminal settlement suppresses pending after crash without model notification", async()=>{
  const f=fixture();f.rows=[event()];await f.eyes.tick();f.eyes=f.build();
  f.eyes.observe=async()=>({schema:"ace.hitl.observation/v1",events:[],settled:[event()]});
  await f.eyes.tick();assert.equal(f.sends.length,1);assert.equal(Object.keys(f.saved.pending).length,0);
  assert.equal(f.saved.acknowledged[event().key],event().revision);
});

it("partial batch acknowledgement never requeues the other already delivered members", async()=>{
  const f=fixture();f.rows=[event(),event("c")];await f.eyes.tick();
  f.eyes.ack(event().key,event().revision);await f.eyes.tick();assert.equal(f.sends.length,1);
  f.eyes.ack(event("c").key,event("c").revision);await f.eyes.tick();assert.equal(f.sends.length,1);
});
it("a recovered source wakes an idle owner even with accepted work awaiting acknowledgement", async () => {
  const f = fixture();
  const held = event("a"), degraded = event("c"), recovered = event("c", "d");
  f.rows = [held, degraded];
  await f.eyes.tick();
  f.eyes.ack(degraded.key, degraded.revision);
  f.rows = [held, recovered];
  await f.eyes.tick();
  assert.deepEqual(f.sends[1], [[recovered.key, {id: recovered.id, revision: recovered.revision,
    kind: "event", ref: "eventc", note: "eventc changed"}]]);
  assert.equal(f.saved.pending[held.key].revision, held.revision);
  await f.eyes.tick();
  assert.equal(f.sends.length, 2, "unchanged delivered revisions do not wake again");
  f.eyes.ack(held.key, held.revision);
  f.eyes.ack(recovered.key, recovered.revision);
  assert.deepEqual(f.saved.pending, {});
});

it("cancelling an in-flight deadline releases coalesced actual events", async()=>{
  const f=fixture();f.eyes.deadline("review",0,"head-a");await f.eyes.tick();
  f.rows=[event()];await f.eyes.tick();f.eyes.cancelDeadline("review");await f.eyes.tick();
  assert.equal(f.sends.length,2);assert.equal(f.sends[1][0][0],event().key);
});
it("restored legacy entries migrate to unique ackable refs", async () => {
  const f = fixture({ enabled: true, retired: false, config: {}, pending: {
    ["a".repeat(64)]: { id: "a".repeat(64), revision: "b".repeat(64) },
    ["c".repeat(64)]: { id: "c".repeat(64), revision: "d".repeat(64) },
  }, acknowledged: {}, deadlines: {}, breaker: null, errors: 0 });
  const entries = Object.values(f.eyes.s.pending);
  assert.deepEqual(entries.map((entry) => entry.ref).sort(), ["restored-1", "restored-2"]);
  assert.ok(entries.every((entry) => /ack id restored-\d/.test(entry.note)), "each note names its ack id");
  assert.ok(entries.every((entry) => !/[a-f0-9]{40,}/.test(entry.note)), "no hashes surface");
  // Presented (status or wake) → the synthetic ref resolves exactly.
  f.eyes.markPresented([{ key: "a".repeat(64), revision: "b".repeat(64) }]);
  f.eyes.ackByRef("restored-1");
  assert.equal(f.saved.pending["a".repeat(64)], undefined);
  assert.ok(f.saved.pending["c".repeat(64)], "the sibling stays pending");
});
it("cancelling an unknown deadline refuses loudly instead of quiet no-op", async()=>{
  const f=fixture();f.eyes.deadline("review",0,"head-a");
  assert.throws(() => f.eyes.cancelDeadline("deadline:review"), /No deadline named deadline:review is registered/);
  assert.throws(() => f.eyes.cancelDeadline("typo"), /No deadline named typo is registered/);
  await f.eyes.tick();
  assert.ok(f.saved.pending["deadline:review"], "the real deadline stays armed");
});

it("unconfirmed host delivery persists a breaker across restart without automatic retry",async()=>{
  const f=fixture();f.rows=[event()];f.eyes.deliveryStatus=()=>"uncertain";
  await f.eyes.tick();await f.eyes.tick();assert.equal(f.saved.breaker.reason,"notification-unconfirmed");
  f.eyes=f.build();for(let i=0;i<10;i++)await f.eyes.tick();
  assert.equal(f.sends.length,1);assert.equal(Object.keys(f.saved.pending).length,1);
  await f.eyes.resume();assert.equal(f.sends.length,2,"only explicit owner resume can retry after reconciliation");
});

it("explicit reconciliation retries uncertain delivery in the same process",async()=>{
  const f=fixture();f.rows=[event()];f.eyes.deliveryStatus=()=>"uncertain";
  await f.eyes.tick();await f.eyes.tick();
  assert.equal(f.saved.breaker.reason,"notification-unconfirmed");
  for(let i=0;i<10;i++)await f.eyes.tick();
  assert.equal(f.sends.length,1,"never retry without explicit reconciliation");
  f.eyes.deliveryStatus=()=>"accepted";
  await f.eyes.resume();await f.eyes.tick();
  assert.equal(f.sends.length,2);
  assert.equal(Object.keys(f.saved.pending).length,1);
  await f.eyes.resume();await f.eyes.tick();
  assert.equal(f.sends.length,2,"confirmed delivery remains suppressed without an ack");
});

it("reconciliation retries only the uncertain batch, retaining earlier confirmed suppression",async()=>{
  const f=fixture();f.rows=[event()];await f.eyes.tick();
  f.rows=[event(),event("c")];await f.eyes.tick();
  assert.equal(f.sends.length,2);
  f.eyes.deliveryStatus=()=>"uncertain";await f.eyes.tick();
  assert.equal(f.saved.breaker.reason,"notification-unconfirmed");
  f.eyes.deliveryStatus=()=>"accepted";
  await f.eyes.resume();await f.eyes.tick();
  assert.equal(f.sends.length,3);
  assert.deepEqual(f.sends[2].map(([key])=>key),[event("c").key]);
  assert.equal(Object.keys(f.saved.pending).length,2,"delivery does not acknowledge either revision");
});

// The real installed ARM64 lab needed 17 seconds to read two worktrees.
it("uses a bounded observation timeout by default and validates overrides", async () => {
  const f = fixture();
  let timeout;
  f.eyes.observe = async config => { timeout = config.timeoutMs; return { schema: "ace.hitl.observation/v1", events: [] }; };
  await f.eyes.tick();
  assert.equal(timeout, 60000);
  assert.equal(validateConfig({ timeoutMs: 120000 }).timeoutMs, 120000);
  assert.throws(() => validateConfig({ timeoutMs: 120001 }), /timeoutMs/);
});

it("delivers a deadline that expires during a slow observation", async () => {
  const f = fixture();
  f.eyes.deadline("review", 100, "head-a");
  f.eyes.observe = async () => { f.time = 101; return { schema: "ace.hitl.observation/v1", events: [] }; };
  await f.eyes.tick();
  assert.equal(f.sends.length, 1);
  assert.equal(f.sends[0][0][0], "deadline:review");
});

it("observation allowance renews autonomously after exhaustion and restart", async () => {
  const f = fixture(); f.eyes.start({ maxObservationsPerHour: 1 });
  await f.eyes.tick();
  f.rows = [event()]; f.time = 10000;
  await f.eyes.tick();
  assert.equal(f.observations, 1);
  assert.equal(f.saved.breaker, null);
  f.eyes.dispose(); f.eyes = f.build();
  f.time = 3599999; await f.eyes.tick();
  assert.equal(f.observations, 1);
  assert.equal(f.sends.length, 0);
  f.time = 3600000; await f.eyes.tick();
  assert.equal(f.observations, 2);
  assert.equal(f.sends.length, 1);
  assert.equal(f.saved.pending[event().key].revision, event().revision);
  f.eyes.ack(event().key, event().revision);
  f.time = 7200000; await f.eyes.tick();
  assert.equal(f.sends.length, 1);
});

it("local deadlines remain live when the source allowance is exhausted", async () => {
  const f = fixture(); f.eyes.start({maxObservationsPerHour:1});
  await f.eyes.tick(); f.eyes.deadline("startup",60000,"session-1");
  f.time=60000; await f.eyes.tick({scheduled:true});
  assert.equal(f.observations,1);
  assert.equal(f.sends.length,1);
  assert.equal(f.sends[0][0][0],"deadline:startup");
  f.eyes.cancelDeadline("startup"); f.time=90000;
  await f.eyes.tick({scheduled:true});
  assert.equal(f.sends.length,1);
  assert.equal(f.saved.breaker,null);
});

it("scheduled acquisition rounds allowance cadence to timer boundaries", async()=>{
  const f=fixture();f.eyes.start({intervalSeconds:20,maxObservationsPerHour:120});
  await f.eyes.tick({scheduled:true});
  f.time=20000;await f.eyes.tick({scheduled:true});assert.equal(f.observations,1);
  f.time=40000;await f.eyes.tick({scheduled:true});assert.equal(f.observations,2);
});

describe("pending descriptors and short-id acknowledgement (8yf.t.imq)", () => {
  const typed = (n, revision, extra) => ({ key: n.repeat(64), revision: revision.repeat(64), id: `ev${n}`, ...extra });

  it("captures bounded semantic descriptors for observed events", async () => {
    const f = fixture();
    f.rows = [typed("a", "b", { type: "report", result: "success", task: "148" }),
      { ...typed("c", "b", { type: "task", status: "in_progress", title: "Fix wake outputs", source_id: "8xs" }), id: "c".repeat(64) }];
    await f.eyes.tick();
    assert.deepEqual(f.saved.pending["a".repeat(64)], { id: "eva", revision: "b".repeat(64),
      kind: "report", ref: "eva", note: "report eva success (task 148)" });
    assert.deepEqual(f.saved.pending["c".repeat(64)], { id: "c".repeat(64), revision: "b".repeat(64),
      kind: "task", ref: "8xs", note: 'task 8xs "Fix wake outputs" → in_progress' });
  });

  it("refreshes the descriptor when a revision changes", async () => {
    const f = fixture();
    f.rows = [typed("a", "b", { type: "task", status: "in_progress", source_id: "8xs" })];
    await f.eyes.tick();
    f.eyes.ack("a".repeat(64), "b".repeat(64));
    f.rows = [typed("a", "c", { type: "task", status: "done", source_id: "8xs" })];
    await f.eyes.tick();
    assert.equal(f.saved.pending["a".repeat(64)].note, "task 8xs → done");
  });

  it("describes due deadlines with their deadline:<name> token", async () => {
    const f = fixture();
    f.eyes.deadline("review", 100, "head-a");
    f.time = 100;
    await f.eyes.tick();
    assert.deepEqual(f.saved.pending["deadline:review"], { id: "review", revision: f.saved.pending["deadline:review"].revision,
      kind: "deadline", ref: "review", note: "deadline:review reached" });
  });

  it("ackByRef resolves one pending event by ref, composite or deadline key", async () => {
    const f = fixture();
    f.rows = [typed("a", "b", { type: "question" })];
    await f.eyes.tick();
    f.eyes.ackByRef("question:eva");
    assert.equal(f.saved.pending["a".repeat(64)], undefined);
    f.rows = [typed("a", "c", { type: "question" })];
    await f.eyes.tick();
    f.eyes.ackByRef("eva");
    assert.equal(f.saved.pending["a".repeat(64)], undefined);
    f.eyes.deadline("review", 0, "head-a");
    await f.eyes.tick();
    f.eyes.ackByRef("deadline:review");
    assert.equal(f.saved.pending["deadline:review"], undefined);
  });

  it("ackByRef refuses unknown ids without side effects", async () => {
    const f = fixture();
    f.rows = [typed("a", "b", { type: "task", source_id: "8xs" }), typed("c", "b", { type: "task", source_id: "8xs" })];
    await f.eyes.tick();
    assert.throws(() => f.eyes.ackByRef("missing"), /No pending event matches/);
    assert.equal(Object.keys(f.eyes.s.pending).length, 2, "refusals never ack");
  });

  it("colliding refs stay unique and resolvable at ingest", async () => {
    const f = fixture();
    f.rows = [typed("a", "b", { type: "task", source_id: "8xs", status: "running" }), typed("c", "b", { type: "task", source_id: "8xs", status: "failed" })];
    await f.eyes.tick();
    const entries = Object.values(f.eyes.s.pending);
    assert.deepEqual(entries.map((entry) => entry.ref).sort(), ["8xs", "8xs#2"], "the second colliding event gets a numbered ref");
    assert.match(entries.find((entry) => entry.ref === "8xs#2").note, /task 8xs#2 → failed/);
    f.eyes.ackByRef("task:8xs");
    f.eyes.ackByRef("task:8xs#2");
    assert.equal(Object.keys(f.eyes.s.pending).length, 0, "both uniquely-named events resolve");
  });

  it("directly duplicated injected entries are still refused without side effects", async () => {
    const f = fixture();
    f.eyes.s.pending["a".repeat(64)] = { id: "x1", revision: "b".repeat(64), kind: "task", ref: "t9", note: "task t9 changed" };
    f.eyes.s.pending["c".repeat(64)] = { id: "x2", revision: "b".repeat(64), kind: "task", ref: "t9", note: "task t9 changed" };
    f.eyes.markPresented([{ key: "a".repeat(64), revision: "b".repeat(64) }, { key: "c".repeat(64), revision: "b".repeat(64) }]);
    assert.throws(() => f.eyes.ackByRef("task:t9"), /no id form disambiguates identical identities/);
    assert.equal(Object.keys(f.eyes.s.pending).length, 2, "refusals never ack");
  });

  it("remote pr rows deliver with a readable ref and acknowledge by it", async () => {
    const f = fixture();
    // Producer shape after wire_events: 64-hex id/key, no source_id, forge data only.
    f.rows = [{ key: "a".repeat(64), revision: "b".repeat(64), id: "a".repeat(64),
      type: "pr", forge: "forgejo-lab", number: 93, state: "open", title: "Digest wake output" }];
    await f.eyes.tick();
    const entry = Object.values(f.saved.pending)[0];
    assert.equal(entry.ref, "forgejo-lab#93");
    assert.equal(entry.kind, "pr");
    assert.match(entry.note, /^pr forgejo-lab#93 open/);
    assert.doesNotMatch(entry.note, /[a-f0-9]{40,}/);
    f.eyes.ackByRef("pr:forgejo-lab#93");
    assert.equal(Object.keys(f.saved.pending).length, 0);
  });

  it("restored entries acknowledge by their non-hash persisted id once presented", async () => {
    const f = fixture();
    f.eyes.s.pending["a".repeat(64)] = { id: "q-8xjq", revision: "b".repeat(64) };
    assert.throws(() => f.eyes.ackByRef("q-8xjq"), /No revision of q-8xjq was presented in this session/);
    // Rendering it (status output or wake) presents the exact revision.
    f.eyes.markPresented([{ key: "a".repeat(64), revision: "b".repeat(64) }]);
    f.eyes.ackByRef("q-8xjq");
    assert.equal(f.saved.pending["a".repeat(64)], undefined);
    assert.equal(f.saved.acknowledged["a".repeat(64)], "b".repeat(64));
    // Hash-shaped persisted ids stay refused: acknowledgement never matches a hash.
    f.eyes.s.pending["c".repeat(64)] = { id: "d".repeat(64), revision: "e".repeat(64) };
    assert.throws(() => f.eyes.ackByRef("d".repeat(64)), /No pending event matches/);
    assert.ok(f.eyes.s.pending["c".repeat(64)], "the hash-id refusal keeps the entry pending");
  });

  it("restored entries without descriptors are delivered and render without hash leakage", async () => {
    const f = fixture();
    f.eyes.start({});
    f.eyes.s.pending["a".repeat(64)] = { id: "a".repeat(64), revision: "b".repeat(64) };
    await f.eyes.tick();
    assert.deepEqual(f.sends.at(-1), [["a".repeat(64), { id: "a".repeat(64), revision: "b".repeat(64) }]]);
    const { renderWake } = await import("../handbook/extensions/ace-wake/wake/eyes-digest.js");
    const text = renderWake(f.sends.at(-1));
    assert.match(text, /event changed/);
    assert.doesNotMatch(text, /a{40,}/);
  });

  it("a stale short-ref ack preserves the newer unseen revision, which re-reports", async () => {
    const f = fixture();
    const key = "a".repeat(64);
    f.rows = [typed("a", "b", { type: "task", source_id: "t1", status: "pending" })];
    await f.eyes.tick();
    f.eyes.canDeliver = () => false;
    f.rows = [typed("a", "c", { type: "task", source_id: "t1", status: "failed" })];
    await f.eyes.tick();
    assert.equal(f.eyes.s.pending[key].revision, "c".repeat(64), "the newer revision replaced the entry unseen");
    const staleEntry = f.eyes.ackByRef("task:t1");
    assert.equal(staleEntry.stale, true, "the stale branch is visible to the caller");
    assert.equal(f.saved.acknowledged[key], "b".repeat(64), "only the presented revision is acknowledged");
    assert.equal(f.saved.pending[key].revision, "c".repeat(64), "the newer unseen revision stays pending");
    f.eyes.canDeliver = () => true;
    await f.eyes.tick();
    assert.equal(f.sends.at(-1)[0][0], key, "the preserved revision re-reports");
    assert.equal(f.sends.at(-1)[0][1].revision, "c".repeat(64));
  });

  it("ack refuses a revision that was never presented this session", async () => {
    const f = fixture();
    f.eyes.s.pending["a".repeat(64)] = { id: "q-restored", revision: "c".repeat(64), kind: "task", ref: "t9", note: "task t9 failed" };
    assert.throws(() => f.eyes.ackByRef("task:t9"), /No revision of task:t9 was presented in this session/);
    assert.equal(f.eyes.s.pending["a".repeat(64)].revision, "c".repeat(64), "refusal keeps the unseen revision pending");
    // Presenting it (status output or wake) makes the exact revision ackable.
    f.eyes.markPresented([{ key: "a".repeat(64), revision: "c".repeat(64) }]);
    f.eyes.ackByRef("task:t9");
    assert.equal(f.saved.pending["a".repeat(64)], undefined);
    assert.equal(f.saved.acknowledged["a".repeat(64)], "c".repeat(64));
  });
});
