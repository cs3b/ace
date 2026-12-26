import assert from "node:assert/strict";
import { it } from "node:test";
import fs from "node:fs";
import path from "node:path";
import { MAX_STATUS_CHARS, renderProcessing } from "../libexec/ace-watch/wake/eyes-digest.js";
import { fixture,event } from "./command-fixture.mjs";

it("a day of unchanged observations has no delivery or model request; polling is counted separately",async t=>{
  const f=fixture();t.after(f.close);await f.start();
  for(let tick=0;tick<2880;tick++){
    f.clock+=30000;
    const result=await f.call(["eyes","observe"],{scheduled:true});
    assert.equal(result.events.length,0);assert.equal(result.text,"");
  }
  assert.ok(f.observations>=2800);
  f.events=[event()];f.clock+=30000;
  const changed=await f.call(["eyes","observe"],{scheduled:true});
  assert.equal(changed.events.length,1);await f.confirm(changed);
  f.clock+=30000;assert.equal((await f.call(["eyes","observe"],{scheduled:true})).events.length,0);
});

it("distinct source failures and recovery deliver once, while identical failures stay silent",async t=>{
  const f=fixture();t.after(f.close);await f.start();
  for(const [revision,status,error] of [["b","degraded","offline"],["c","degraded","denied"],["d","ok",undefined]]){
    f.sources={tasks:{status,...(error?{error}:{})}};
    f.events=[{...event(revision),type:"source-health",source_key:"source:tasks",status,error}];
    const result=await f.call(["eyes","observe"]);
    assert.equal(result.events.length,1);assert.match(result.text,/ace-overseer observe/);await f.confirm(result);
    assert.equal((await f.call(["eyes","observe"])).events.length,0);
  }
});

it("busy and suspended targets retain changes; explicit confirmation is distinct from settlement",async t=>{
  const f=fixture();t.after(f.close);await f.start();const target={target:"pi:session"};
  f.events=[event()];assert.equal((await f.call(["eyes","observe"],target)).events.length,0);
  await f.call(["delivery","ready"],target);await f.call(["delivery","suspend"],target);
  assert.equal((await f.call(["eyes","observe"],target)).events.length,0);
  await f.call(["delivery","settle"],target);
  const first=await f.call(["eyes","observe"],target);assert.equal(first.events.length,1);
  await f.call(["delivery","settle"],target);
  assert.equal(f.state.targets["pi:session"].status,"waiting");
  f.events=[event("c","failed")];assert.equal((await f.call(["eyes","observe"],target)).events.length,0);
  await f.confirm(first,target);
  assert.equal((await f.call(["eyes","observe"],target)).events.length,1);
});

it("a known rejected submission retries without a new filesystem or source event",async t=>{
  const f=fixture();t.after(f.close);await f.start();f.events=[event()];
  const result=await f.call(["eyes","observe"]);
  await f.call(["delivery","reject",result.events[0].id]);
  assert.equal((await f.call(["eyes","observe"])).events.length,1);
  assert.equal(Object.keys(f.state.eyes.pending).length,1);
});

it("shows a matched worker error after eight unmatched reports without acknowledging or re-waking", async t => {
  const f = fixture(); t.after(f.close); await f.start();
  const target = {target:"pi:manager"};
  f.events = Array.from({length:9}, (_, i) => ({
    type:"report", id:`report${i}`, key:String(i).repeat(64), revision:"b".repeat(64), status:"recorded",
  }));
  await f.call(["eyes","observe"], target);
  f.receipt = {dry_run:false, counts:{error:1, unmatched:8}, outcomes:f.events.map(({key, revision, id}, i) => ({
    key, revision, event_id:id, status:i === 8 ? "error" : "unmatched",
    message:i === 8 ? "step held open" : "commission inactive", accepted:i === 8,
    cleanup:i === 8 ? "complete" : "pending", acknowledge:false,
  }))};
  const result = await f.call(["eyes","process-reports"], {...target, present:true});
  assert.match(result.text, /9 outcomes — 1 error, 8 unmatched\n- report8 error — step held open/);
  assert.match(result.text, /\(\+2 more outcomes\)\nacknowledged 0 completed report revision/);
  assert.doesNotMatch(result.text, /report[67]|[0-9a-f]{64}/);
  assert.equal(result.processing.acknowledged, 0);
  assert.deepEqual(result.events, []);
  assert.equal(f.state.eyes.window.wakes, 0);
  assert.deepEqual(f.state.eyes.acknowledged, {});
  assert.equal(Object.keys(f.state.eyes.pending).length, 9);
  const presented = f.state.targets[target.target].presented;
  assert.deepEqual(presented, [8,0,1,2,3,4,5].map(i => [String(i).repeat(64),"b".repeat(64)]));
  await assert.rejects(f.call(["eyes","ack","report7"], target), /presented/);
});

it("uses the actual pending count for presentation when the footer changes the byte budget", async t => {
  const f = fixture(); t.after(f.close); await f.start();
  const target = {target:"pi:manager"};
  f.events = Array.from({length:142}, (_, i) => ({
    type:i < 45 ? "report" : "task", id:`r${i}`, key:String(i).padStart(64,"0"),
    revision:"b".repeat(64), status:"recorded",
  }));
  await f.call(["eyes","observe"], target);
  f.receipt = {dry_run:false, counts:{error:1, unmatched:7}, outcomes:f.events.slice(0,8).map(({key, revision, id}, i) => ({
    key, revision, event_id:id, status:i === 7 ? "error" : "unmatched", message:"条".repeat(68),
  }))};
  // Eight rows fit exactly with a one-digit pending count. The real
  // three-digit count must trigger the same overflow choice for both views.
  const space = MAX_STATUS_CHARS - Buffer.byteLength(renderProcessing(f.receipt, 0));
  for (let i = 0; i < space; i++) f.receipt.outcomes[i % 8].message += "x";
  const singleDigit = renderProcessing(f.receipt, 0);
  assert.equal(Buffer.byteLength(singleDigit), MAX_STATUS_CHARS);
  assert.doesNotMatch(singleDigit, /more outcomes/);
  const result = await f.call(["eyes","process-reports"], {...target, present:true});
  assert.equal(result.text, renderProcessing(f.receipt, 142));
  assert.match(result.text, /\n- r7 error/);
  assert.match(result.text, /\(\+1 more outcomes\)/);
  assert.doesNotMatch(result.text, /r6 unmatched/);
  assert.deepEqual(f.state.targets[target.target].presented,
    [7,0,1,2,3,4,5].map(i => [f.events[i].key,f.events[i].revision]));
  await assert.rejects(f.call(["eyes","ack","r6"], target), /presented/);
});

it("only actually rendered receipt rows authorize model ACK; terminal and operator views do not",async t=>{
  const f=fixture();t.after(f.close);await f.start();
  const target={target:"pi:session"};f.events=[event()];
  await f.call(["eyes","observe"],target);
  await f.call(["eyes","status"],{target:"operator:session",present:true});
  await assert.rejects(f.call(["eyes","ack","t1"],target),/presented/);
  f.receipt={dry_run:false,counts:{needs_answer:1},outcomes:[{key:"a".repeat(64),revision:"b".repeat(64),event_id:"t1",status:"needs_answer",message:"answer required"}]};
  await f.call(["eyes","process-reports"],{...target,present:true});
  f.events=[event("c","failed")];await f.call(["eyes","observe"],target);
  await f.call(["eyes","ack","t1"],target);
  assert.equal(f.state.eyes.pending["a".repeat(64)].revision,"c".repeat(64));
});

for (const [ack, refs] of [
  ["ace-t.vj3", ["ace-t.vj3", "ace-t.vj3#2"]],
  ["worktree:ace-t.vj3#2", ["ace-t.vj3", "ace-t.vj3#2", "ace-t.vj3#3"]],
  ["event-1", ["event-1", "event-2"]],
]) {
  it(`repeated ACK of ${ack} cannot adopt a pending peer after snapshot restore`, async t => {
    const f = fixture(); t.after(f.close); await f.start();
    const target = {target:"pi:session"};
    const rows = refs.map((ref, i) => ({
      key:String(i).repeat(64), revision:"b".repeat(64), id:String(i).repeat(64),
      ...(ref.startsWith("event-") ? {} : {type:i ? "worktree" : "executor", path:`/project/${i}/ace-t.vj3`}),
    }));
    f.events = rows;
    await f.call(["delivery","ready"], target);
    const delivery = await f.call(["eyes","observe"], target);
    await f.confirm(delivery, target);
    // Each command restores the persisted ledger and target presentation.
    const all = await f.call(["eyes","status"], {...target,present:true});
    for (const ref of refs) assert.ok(all.text.includes(ref));
    const survivor = rows.at(-1), stable = refs.at(-1);
    const accepted = rows.at(-2);
    await f.call(["eyes","ack",ack], target);
    for (const order of [rows, [...rows].reverse()]) {
      f.events = order;
      assert.deepEqual((await f.call(["eyes","observe"], target)).events, []);
      await assert.rejects(f.call(["eyes","ack",ack], target), /No pending event matches/);
      assert.deepEqual(f.state.eyes.acknowledged, {[accepted.key]:accepted.revision});
      assert.equal(f.state.eyes.pending[survivor.key].ref, stable);
    }
    assert.equal(f.state.eyes.window.wakes, 1);
    survivor.revision = "c".repeat(64);
    await f.call(["delivery","busy"], target);
    await f.call(["eyes","observe"], target);
    assert.match((await f.call(["eyes","ack",stable], target)).text, /newer revision remains pending/);
    const pending = f.state.eyes.pending[survivor.key];
    assert.equal(pending.revision, survivor.revision);
    assert.equal(pending.ref, stable);
    assert.ok(pending.note.includes(stable));
    await f.call(["delivery","ready"], target);
    assert.equal((await f.call(["eyes","observe"], target)).events.length, 1);
  });
}

it("settlement preserves a pending report's ref while a new revision replaces its receipt", async t => {
  const f = fixture(); t.after(f.close); await f.start();
  const target = {target:"pi:session"};
  const first = {...event(), type:"report", terminal_receipt:"1".repeat(64)};
  const second = {...first, key:"d".repeat(64), id:"event2", terminal_receipt:"2".repeat(64)};
  f.events = [first, second];
  await f.call(["eyes","observe"], target);
  await f.call(["eyes","status"], {...target,present:true});
  f.settled = [first];
  f.events = [second];
  await f.call(["eyes","observe"], target);
  await assert.rejects(f.call(["eyes","ack","report:t1"], target), /No pending event matches/);
  assert.equal(f.state.eyes.pending[second.key].terminalReceipt, second.terminal_receipt);
  f.events = [{...second, revision:"c".repeat(64), terminal_receipt:"3".repeat(64)}];
  await f.call(["eyes","observe"], target);
  assert.equal(f.state.eyes.pending[second.key].ref, "t1#2");
  assert.equal(f.state.eyes.pending[second.key].terminalReceipt, f.events[0].terminal_receipt);
  await assert.rejects(f.call(["eyes","ack","t1#2"], {target:"pi:other"}), /presented/);
  assert.match((await f.call(["eyes","ack","t1#2"], target)).text, /newer revision remains pending/);
  assert.equal(f.state.eyes.pending[second.key].revision, f.events[0].revision);
});

it("UTF-8 payload bounds do not authorize a truncated-away revision",async t=>{
  const f=fixture();t.after(f.close);await f.start();
  f.events=Array.from({length:40},(_,i)=>({key:i.toString(16).padStart(64,"0"),revision:"b".repeat(64),id:`e${i}`,type:"task",source_id:`t${i}`,title:"界".repeat(80)}));
  const target={target:"pi:session"};await f.call(["eyes","observe"],target);
  const result=await f.call(["eyes","status"],{...target,present:true});
  assert.ok(Buffer.byteLength(result.text)<=2048);
  const presented=f.state.targets["pi:session"].presented;
  assert.ok(presented.length<40);
  const unseen=f.events.find(row=>!presented.some(([key])=>key===row.key));
  await assert.rejects(f.call(["eyes","ack",unseen.source_id],target),/presented/);
});

it("watch events are compact semantic deltas and stale removed/replaced handles are rejected",async t=>{
  const f=fixture();t.after(f.close);const file=path.join(f.cwd,"file");fs.writeFileSync(file,"old");
  await f.call(["watch","add","x"],{path:file,message:"inspect"});
  const generation=f.state.subscriptions.watches[0].generation;
  const delta=JSON.stringify([{path:file,kind:"modified",before:"a".repeat(64),after:"b".repeat(64),excerpt:"new"}]);
  const result=await f.call(["watch","notify","x"],{revision:generation,delta});
  assert.doesNotMatch(result.text,/[a-f0-9]{64}/);assert.ok(result.text.split("\n").length<=3);
  await f.call(["watch","remove","x"]);await f.call(["watch","add","x"],{path:file,message:"replacement"});
  await assert.rejects(f.call(["watch","notify","x"],{revision:generation,delta}),/replaced/);
});

it("observation errors clear stale readiness and never silently authorize report processing",async t=>{
  const f=fixture();t.after(f.close);await f.start();f.unavailable=true;
  await assert.rejects(f.call(["eyes","observe"]),/Observation unavailable/);
  assert.equal(f.state.observerEvidence.observedAt,null);
  await assert.rejects(f.call(["eyes","process-reports"]),/unavailable/);
  f.unavailable=false;await f.call(["eyes","observe"]);assert.ok(f.state.observerEvidence.observedAt);
});

it("subscription and Eyes delivery serialize on one target without overwriting outstanding receipts",async t=>{
  const f=fixture();t.after(f.close);await f.start();const target={target:"pi:session"};
  await f.call(["delivery","active"],target);
  await f.call(["loop","add","timer"],{...target,interval:1,message:"tick"});f.clock+=1000;
  const queued=await f.call(["loop","tick","timer"],target);assert.equal(queued.events.length,1);
  f.events=[event()];await f.call(["delivery","ready"],target);
  assert.equal((await f.call(["eyes","observe"],target)).events.length,0);
  assert.equal(f.state.targets["pi:session"].attempt.id,queued.events[0].id);
  await f.confirm(queued,target);
  assert.equal((await f.call(["eyes","observe"],target)).events.length,1);
});

it("watch failure is actionable and repeated identical failures do not emit again",async t=>{
  const f=fixture();t.after(f.close);const file=path.join(f.cwd,"file");fs.writeFileSync(file,"old");
  await f.call(["watch","add","x"],{path:file,message:"inspect"});
  const failed=await f.call(["watch","fail","x"],{message:"unreadable"});
  assert.match(failed.text,/owner ace-watch/);await f.confirm(failed);
  assert.equal((await f.call(["watch","fail","x"],{message:"unreadable"})).events.length,0);
  assert.match((await f.call(["watch","list"])).text,/ERROR unreadable/);
  const distinct=await f.call(["watch","fail","x"],{message:"permission changed"});assert.equal(distinct.events.length,1);
});

it("a wake authorizes model ACK only after its exact delivery is consumed", async t => {
  const f = fixture(); t.after(f.close); await f.start();
  const target = {target: "pi:session"};
  await f.call(["delivery", "ready"], target);
  f.events = [event()];
  const first = await f.call(["eyes", "observe"], target);
  await assert.rejects(f.call(["eyes", "ack", "t1"], target), /presented/);
  await f.call(["delivery", "reject", first.events[0].id], target);
  await assert.rejects(f.call(["eyes", "ack", "t1"], target), /presented/);
  const retry = await f.call(["eyes", "observe"], target);
  await assert.rejects(f.call(["delivery", "confirm", first.events[0].id], target), /outstanding/);
  await f.confirm(retry, target);
  await f.call(["eyes", "ack", "t1"], target);
  assert.equal(Object.keys(f.state.eyes.pending).length, 0);
});

it("explicit resume retries the exact uncertain timer without settling pending work", async t => {
  const f = fixture(); t.after(f.close); await f.start();
  const target = {target: "pi:session"};
  await f.call(["delivery", "ready"], target);
  await f.call(["loop", "add", "timer"], {...target, interval: 1, message: "tick"});
  f.clock += 1000;
  const first = await f.call(["loop", "tick", "timer"], target);
  await f.call(["delivery", "uncertain"], target);
  await f.call(["delivery", "settle"], target);
  const retry = await f.call(["eyes", "resume"], {...target, quota_verified: true});
  assert.equal(retry.events.length, 1);
  assert.notEqual(retry.events[0].id, first.events[0].id);
  assert.equal(retry.events[0].text, first.events[0].text);
  assert.ok(f.state.subscriptions.pending["loop:timer"]);
  await f.confirm(retry, target);
  assert.equal(f.state.subscriptions.pending["loop:timer"], undefined);
});

it("prototype property names are ordinary independent delivery targets", async t => {
  const f = fixture(); t.after(f.close);
  for (const target of ["constructor", "__proto__"]) {
    // Leading underscores are refused by the public target grammar.
    if (target.startsWith("_")) {
      await assert.rejects(f.call(["delivery", "ready"], {target}), /Invalid delivery target/);
    } else {
      await f.call(["delivery", "ready"], {target});
      assert.equal(f.state.targets[target].ready, true);
    }
  }
});

it("an ACK of the prior view preserves a newer in-flight delivery", async t => {
  const f = fixture(); t.after(f.close); await f.start();
  const target = {target: "pi:session"};
  await f.call(["delivery", "ready"], target);
  f.events = [event()];
  await f.confirm(await f.call(["eyes", "observe"], target), target);
  f.events = [event("c", "failed")];
  const newer = await f.call(["eyes", "observe"], target);
  await f.call(["eyes", "ack", "t1"], target);
  assert.equal(f.state.eyes.pending["a".repeat(64)].revision, "c".repeat(64));
  await f.confirm(newer, target);
  assert.equal((await f.call(["eyes", "observe"], target)).events.length, 0);
});

it("deferring automatic delivery preserves queued notifications and direct receipts across repeated settlement", async t => {
  const f = fixture(); t.after(f.close); await f.start();
  const active = {target:"pi:manager"};
  const held = {...active, defer_delivery:true};
  const receipt = "d".repeat(64);
  await f.call(["delivery","settle",receipt],held);
  await f.call(["loop","add","timer"],{...held,interval:1,message:"check"});
  f.clock += 1000;
  assert.deepEqual((await f.call(["loop","tick","timer"],held)).events,[]);
  f.events = [{...event(),type:"report",terminal_receipt:receipt}];
  for (let count = 0; count < 2; count++) {
    await f.call(["delivery","settle"],held);
    assert.deepEqual((await f.call(["delivery","drain"],held)).events,[]);
    assert.deepEqual((await f.call(["eyes","observe"],held)).events,[]);
  }
  assert.deepEqual(f.state.targets[held.target].sent,[]);
  assert.deepEqual(f.state.targets[held.target].notifications,{});
  assert.equal((await f.call(["delivery","receipt",receipt],active)).text,"settled");
  assert.deepEqual((await f.call(["eyes","observe"],active)).events,[]);
  assert.equal(f.state.eyes.window.wakes,0);
  const queued = await f.call(["delivery","drain"],active);
  assert.equal(queued.events[0].kind,"loop");
  await f.confirm(queued,active);
  assert.deepEqual(f.state.subscriptions.pending,{});
});

it("a commissioning session retains exact pre-start revisions without receipt or ACK authority", async t => {
  const f = fixture(); t.after(f.close);
  const target = "pi:fresh", options = {target, changes_only:true};
  const call = (...args) => f.call(args, options);
  const owner = {...event(), type:"overseer-task", source_id:"owner"};
  const report = {...event(), key:"c".repeat(64), type:"report", source_id:"report1", terminal_receipt:"d".repeat(64)};
  f.events = [owner, report];
  await f.start();
  await call("state", "import");
  await call("delivery", "busy");
  const changed = {...owner, revision:"e".repeat(64), commission_active:true};
  f.events = [changed, report];
  await f.call(["eyes", "start"], {...options, config:path.join(f.cwd, "eyes.json")});
  // A repeated attach before the starter completes must not rebase away the change.
  await call("state", "import");
  await call("delivery", "settle-busy");
  assert.deepEqual((await call("eyes", "observe")).events, []);
  assert.equal(f.state.eyes.window.wakes, 0);
  assert.deepEqual(f.state.targets[target].presented, []);
  await call("delivery", "ready");
  const wake = await call("eyes", "observe");
  assert.equal(wake.events.length, 1);
  assert.match(wake.text, /overseer-task owner/);
  assert.doesNotMatch(wake.text, /report1|more pending/);
  await f.confirm(wake, options);
  assert.deepEqual((await call("eyes", "observe")).events, []);
  assert.deepEqual(f.state.targets[target].presented, [[owner.key, changed.revision]]);
  assert.deepEqual(f.state.eyes.acknowledged, {});
  const question = {...event(), key:"f".repeat(64), type:"question", source_id:"new-question"};
  f.events = [changed, {...report, revision:"9".repeat(64)}, question];
  const fresh = await call("eyes", "observe");
  assert.match(fresh.text, /new-question/);
  assert.match(fresh.text, /report1/);
  assert.deepEqual(fresh.events[0].receipts, [report.terminal_receipt]);
  await f.confirm(fresh, options);
  assert.deepEqual((await call("eyes", "observe")).events, []);
  assert.equal(f.state.eyes.window.wakes, 2);
  assert.equal(Object.keys(f.state.eyes.pending).length, 3);

  // The same authorized revision remains actionable in a new session.
  const next = {...options, target:"pi:restart"};
  await f.call(["state","import"], next);
  await f.call(["delivery","ready"], next);
  const restart = await f.call(["eyes","observe"], next);
  assert.match(restart.text, /overseer-task owner/);
  assert.doesNotMatch(restart.text, /report1|new-question/);
  const standalone = await f.call(["eyes","observe"]);
  assert.match(standalone.text, /report1/);
  assert.match(standalone.text, /new-question/);
});

it("an active owner remains visible when fresh changes exceed the wake digest", async t => {
  const f = fixture(); t.after(f.close);
  const options = {target:"pi:fresh", changes_only:true};
  const rows = Array.from({length:24}, (_, i) => ({...event(), key:i.toString(16).padStart(64,"0"), source_id:"task"+i}));
  const owner = {...event(), type:"overseer-task", source_id:"owner"};
  f.events = [...rows, owner];
  await f.start();
  await f.call(["state","import"], options);
  f.events = [...rows, {...owner, commission_active:true}].map(row => ({...row, revision:"d".repeat(64)}));
  await f.call(["delivery","ready"], options);
  const wake = await f.call(["eyes","observe"], options);
  assert.match(wake.text.split("\n")[1], /overseer-task owner/);
  await f.confirm(wake, options);
  assert.equal(f.state.targets[options.target].presented[0][0], owner.key);
  const next = await f.call(["eyes","observe"], options);
  assert.match(next.text, /task19/);
  assert.doesNotMatch(next.text, /overseer-task/);
});

it("ACKed reversions and other settlements leave inherited pending revisions quiet", async t => {
  const f = fixture(); t.after(f.close);
  const options = {target:"pi:fresh", changes_only:true};
  const a = event("a"), b = event("b", "failed");
  f.events = [a];
  await f.start();
  await f.call(["eyes","ack","t1"], {revision:a.revision});
  f.events = [b];
  await f.call(["eyes","observe"], {defer_delivery:true});
  await f.call(["state","import"], options);
  await f.call(["delivery","ready"], options);
  for (const settled of [false, true]) {
    f.events = settled ? [] : [a];
    f.settled = settled ? [a] : [];
    assert.deepEqual((await f.call(["eyes","observe"], options)).events, []);
    assert.deepEqual(f.state.targets[options.target].presented, []);
    assert.equal(f.state.eyes.pending[a.key].revision, b.revision);
    assert.deepEqual(f.state.eyes.acknowledged, {[a.key]:a.revision});
    assert.equal(f.state.eyes.window.wakes, 0);
  }
  f.settled = [];
  f.events = [event("c")];
  const wake = await f.call(["eyes","observe"], options);
  assert.equal(wake.events.length, 1);
  await f.confirm(wake, options);
  assert.deepEqual((await f.call(["eyes","observe"], options)).events, []);
});

it("an inherited commission requires current evidence after source degradation", async t => {
  const f = fixture(); t.after(f.close);
  const options = {target:"pi:fresh", changes_only:true};
  const owner = {...event(), type:"overseer-task", commission_active:true};
  f.events = [owner];
  await f.start();
  f.sources = {overseer_tasks:{status:"degraded"}};
  f.events = [{...event(), key:"c".repeat(64), type:"source-health", source_key:"source:overseer_tasks", status:"degraded"}];
  await f.call(["eyes","observe"], {defer_delivery:true});
  await f.call(["state","import"], options);
  await f.call(["delivery","ready"], options);
  assert.deepEqual((await f.call(["eyes","observe"], options)).events, []);
  f.events.push(owner);
  assert.deepEqual((await f.call(["eyes","observe"], options)).events, []);
  f.sources = {overseer_tasks:{status:"ok"}};
  const wake = await f.call(["eyes","observe"], options);
  assert.match(wake.text, /overseer-task t1/);
  await f.confirm(wake, options);
  assert.deepEqual((await f.call(["eyes","observe"], options)).events, []);
  assert.equal(f.state.eyes.window.wakes, 1);
});

it("the initial baseline includes validated legacy Eyes imports", async t => {
  const old = fixture(), f = fixture(); t.after(old.close); t.after(f.close);
  const options = {target:"pi:fresh", changes_only:true};
  old.events = f.events = [event()];
  await old.start();
  await f.call(["state","import"], options, {eyes:old.state.eyes});
  await f.call(["eyes","start"], {...options, config:path.join(old.cwd,"eyes.json")});
  await f.call(["delivery","ready"], options);
  assert.deepEqual((await f.call(["eyes","observe"], options)).events, []);
  assert.equal(f.state.eyes.window.wakes, 0);
  assert.deepEqual(f.state.eyes.pending, old.state.eyes.pending);
  f.events = [event("c")];
  assert.equal((await f.call(["eyes","observe"], options)).events.length, 1);
});

it("a report acquired while busy survives restart after its commissioned owner was ACKed", async t => {
  const f = fixture(); t.after(f.close);
  const first = {target:"pi:first", changes_only:true}, next = {...first, target:"pi:restart"};
  const owner = {...event(), type:"overseer-task", source_id:"owner", commission_active:true};
  const report = {...event(), key:"c".repeat(64), type:"report", source_id:"result", assignment:"a1",
    commission_report:true, terminal_receipt:"d".repeat(64)};
  const unrelated = {...report, key:"e".repeat(64), source_id:"history", assignment:"a2", commission_report:false, terminal_receipt:"f".repeat(64)};
  await f.start();
  f.events = [owner];
  await f.call(["state","import"], first);
  await f.call(["delivery","ready"], first);
  await f.confirm(await f.call(["eyes","observe"], first), first);
  await f.call(["eyes","ack","owner"], first);
  await f.call(["delivery","busy"], first);
  f.events = [unrelated, report, owner];
  assert.deepEqual((await f.call(["eyes","observe"], first)).events, []);
  await f.call(["state","import"], next);
  await f.call(["delivery","busy"], next);
  await f.call(["eyes","start"], {...next, config:path.join(f.cwd,"eyes.json")});
  await f.call(["delivery","settle-busy"], next);
  assert.deepEqual((await f.call(["eyes","observe"], next)).events, []);
  await f.call(["delivery","ready"], next);
  const wake = await f.call(["eyes","observe"], next);
  assert.equal(wake.events.length, 1);
  assert.match(wake.text, /report result/);
  assert.doesNotMatch(wake.text, /history|overseer-task/);
  assert.deepEqual(wake.events[0].receipts, [report.terminal_receipt]);
  await f.confirm(wake, next);
  assert.deepEqual((await f.call(["eyes","observe"], next)).events, []);
  assert.deepEqual(f.state.eyes.acknowledged, {[owner.key]:owner.revision});
  assert.equal(Object.keys(f.state.eyes.pending).length, 2);
});

it("repeated settlement of A preserves the confirmed delivery of B and permits fresh C", async t => {
  const f = fixture(); t.after(f.close);
  const target = "pi:fresh", options = {target, changes_only:true};
  const a = {...event("a"), type:"report"};
  const b = {...event("b"), type:"report", commission_report:true};
  const c = {...event("c"), type:"report", commission_report:true};
  f.events = [a];
  await f.start();
  await f.call(["state","import"], options);
  await f.call(["delivery","ready"], options);
  f.events = [b];
  const initial = await f.call(["eyes","observe"], options);
  assert.equal(initial.events.length, 1);
  await f.confirm(initial, options);
  f.events = [];
  f.settled = [a];
  for (let i = 0; i < 4; i++) {
    assert.deepEqual((await f.call(["eyes","observe"], options)).events, []);
    assert.deepEqual(f.state.targets[target].sent, [[b.key, b.revision]]);
    assert.equal(f.state.eyes.pending[b.key].revision, b.revision);
  }
  assert.equal(f.state.eyes.window.wakes, 1);
  f.settled = [];
  f.events = [c];
  const fresh = await f.call(["eyes","observe"], options);
  assert.equal(fresh.events.length, 1);
  await f.confirm(fresh, options);
  assert.deepEqual(f.state.targets[target].sent, [[c.key, c.revision]]);
  f.events = [];
  f.settled = [c];
  assert.deepEqual((await f.call(["eyes","observe"], options)).events, []);
  assert.deepEqual(f.state.targets[target].sent, []);
  assert.deepEqual(f.state.eyes.pending, {});
  assert.equal(f.state.eyes.acknowledged[c.key], c.revision);
});

it("settlement without a matching pending revision cannot overwrite an explicit ACK", async t => {
  const f = fixture(); t.after(f.close);
  const a = event("a"), b = event("b"), c = event("c");
  f.events = [b];
  await f.start();
  await f.call(["eyes","ack","t1"], {revision:b.revision});
  f.events = [];
  f.settled = [a];
  await f.call(["eyes","observe"]);
  assert.equal(f.state.eyes.acknowledged[b.key], b.revision);
  f.settled = [];
  f.events = [b];
  assert.deepEqual((await f.call(["eyes","observe"])).events, []);
  assert.equal(f.state.eyes.window.wakes, 0);
  f.events = [c];
  assert.equal((await f.call(["eyes","observe"])).events.length, 1);
});
