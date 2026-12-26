import assert from "node:assert/strict";
import { it } from "node:test";
import fs from "node:fs";
import path from "node:path";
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
