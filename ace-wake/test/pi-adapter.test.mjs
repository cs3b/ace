import fs from "node:fs";
import assert from "node:assert/strict";
import { it } from "node:test";
import { EventEmitter } from "node:events";
import { PassThrough } from "node:stream";
import adapter from "../handbook/extensions/ace-wake/index.js";
import { fixture,event } from "./command-fixture.mjs";

async function host(t, env = {}, prepare) {
  const f=fixture();f.actor="pi-session1";t.after(f.close);
  const handlers=new Map(),commands=new Map(),tools=new Map(),entries=[],calls=[],sends=[],notes=[],statuses=[];
  const h={f,commands,tools,entries,calls,sends,notes,statuses,idle:true,pending:false,children:[]};
  const ctx={cwd:f.cwd,model:{id:"fake-model-no-provider"},isIdle:()=>h.idle,hasPendingMessages:()=>h.pending,
    sessionManager:{getSessionId:()=>"session1",getBranch:()=>entries},
    ui:{notify:(...args)=>notes.push(args),setStatus:(...args)=>statuses.push(args)}};
  h.ctx=ctx;
  const pi={on:(name,fn)=>handlers.set(name,fn),registerCommand:(name,def)=>commands.set(name,def),
    registerTool:def=>tools.set(def.name,def),appendEntry:(customType,data)=>entries.push({type:"custom",customType,data}),
    sendUserMessage:(text,options)=>{sends.push({text,options});return h.reject?false:undefined;}};
  h.emit=(name,event={})=>handlers.get(name)?.(event,ctx);
  h.flush=async()=>{for(let i=0;i<20;i++)await new Promise(resolve=>setImmediate(resolve));};
  await prepare?.(f, env);
  adapter(pi,{env,runCLI:async(argv,{input})=>{
    calls.push([...argv]);
    if (h.refuseSettlement && argv.includes("settle-busy")) throw new Error("settlement refused");
    const options={};const args=[];
    for(let i=0;i<argv.length;i++){
      const arg=argv[i];
      if(["--actor","--target","--pid","--config","--message","--command-string"].includes(arg))options[arg.slice(2).replaceAll("-","_")]=argv[++i];
      else if(["--json","--present","--quota-verified"].includes(arg))options[arg.slice(2).replaceAll("-","_")]=true;
      else args.push(arg);
    }
    if(options.pid)options.pid=Number(options.pid);
    return f.call(args,options,input);
  },startRunner:(argv,options)=>{
    const child=new EventEmitter();child.stdout=new PassThrough();child.stderr=new PassThrough();child.stdin=new PassThrough();
    child.exitCode=null;child.kill=()=>{child.exitCode=0;child.emit("exit",0);};
    child.stdin.on("finish",child.kill);h.children.push(child);return child;
  }});
  await h.emit("session_start");
  t.after(()=>h.emit("session_shutdown"));
  h.frame=async result=>{h.children.at(-1).stdout.write(JSON.stringify(result)+"\n");await h.flush();};
  h.target={target:"pi:session1"};
  return h;
}

it("Pi registers the full adapter surface and stores only an actor binding",async t=>{
  const h=await host(t);
  assert.deepEqual([...h.commands.keys()],["loop","watch","eyes"]);assert.ok(h.tools.has("ace_eyes"));
  assert.equal(h.entries.length,1);assert.equal(h.entries[0].customType,"ace-wake-eyes-binding");
  assert.equal(h.entries[0].data.actor,h.f.actor);assert.ok(h.entries[0].data.statePath.endsWith("state.json"));
  assert.equal(h.entries[0].data.pending,undefined);assert.equal(h.children.length,1);
});

it("operator commands use the same CLI parser and a separate presentation target",async t=>{
  const h=await host(t);await h.f.start();h.f.events=[event()];const wake=await h.f.call(["eyes","observe"],h.target);await h.f.confirm(wake,h.target);
  await h.commands.get("eyes").handler("status",h.ctx);
  assert.ok(h.calls.some(argv=>argv.includes("operator:session1")&&argv.includes("--command-string")));
  assert.equal(h.sends.length,0);
  assert.equal(h.f.state.targets["operator:session1"].presented.length,1);
  assert.equal(h.f.state.targets["pi:session1"].presented.length,1); // the explicit earlier wake, not operator status
});

it("actual consumed wake confirms delivery but does not ACK the business event",async t=>{
  const h=await host(t);await h.f.start();h.f.events=[event()];
  const result=await h.f.call(["eyes","observe"],h.target);await h.frame(result);
  assert.equal(h.sends.length,1);assert.equal(h.sends[0].options.deliverAs,"followUp");
  assert.equal(h.f.state.targets["pi:session1"].status,"waiting");
  await h.emit("message_start",{message:{role:"user",content:h.sends[0].text}});
  assert.equal(h.f.state.targets["pi:session1"].status,"accepted");
  assert.equal(Object.keys(h.f.state.eyes.pending).length,1);
  assert.equal((await h.f.call(["eyes","observe"],h.target)).events.length,0);
});

it("busy, queued and no-model races reject known-unsent wakes and retain their revisions",async t=>{
  for(const mode of ["busy","queued","no-model"]){
    const h=await host(t);await h.f.start();h.f.events=[event()];
    const result=await h.f.call(["eyes","observe"],h.target);
    if(mode==="busy")h.idle=false;if(mode==="queued")h.pending=true;if(mode==="no-model")h.ctx.model=undefined;
    await h.frame(result);assert.equal(h.sends.length,0);assert.equal(h.f.state.targets["pi:session1"].status,"accepted");
    assert.equal(Object.keys(h.f.state.eyes.pending).length,1);
  }
});

it("manual compaction suspends delivery and settles without claiming an uncertain submission was accepted",async t=>{
  const h=await host(t);await h.f.start();
  await h.emit("session_before_compact",{reason:"manual"});assert.equal(h.f.state.targets["pi:session1"].suspended,true);
  h.f.events=[event()];assert.equal((await h.f.call(["eyes","observe"],h.target)).events.length,0);
  await h.emit("session_compact_failed",{reason:"manual"});
  const result=await h.f.call(["eyes","observe"],h.target);await h.frame(result);
  await h.emit("agent_settled");assert.equal(h.f.state.targets["pi:session1"].status,"waiting");
});

it("the model tool returns bounded text and scalar metadata, never pending maps or revisions",async t=>{
  const h=await host(t);await h.f.start();
  h.f.events=Array.from({length:40},(_,i)=>({...event(),key:i.toString(16).padStart(64,"0"),id:`e${i}`,source_id:`t${i}`,title:"界".repeat(80)}));
  await h.f.call(["eyes","observe"],h.target);
  const result=await h.tools.get("ace_eyes").execute("tool",{action:"status"},null,null,h.ctx);
  assert.ok(Buffer.byteLength(JSON.stringify(result))<3072);assert.doesNotMatch(JSON.stringify(result),/[a-f0-9]{64}/);
  assert.equal(result.details.pending,40);assert.equal(result.details.sourceHealth.ok,1);
});

it("native stderr is not echoed and reload stops the previous attached runner before replacement",async t=>{
  const h=await host(t);const previous=h.children[0];previous.stderr.write("PRIVATE TRANSPORT BODY");await h.flush();
  assert.doesNotMatch(JSON.stringify(h.statuses),/PRIVATE/);
  await h.emit("session_tree");assert.equal(previous.exitCode,0);assert.equal(h.children.length,2);
  assert.equal(h.entries.filter(e=>e.customType==="ace-wake-eyes").length,0);
});

it("an active run accepts a queued subscription follow-up while Eyes waits for the turn to settle",async t=>{
  const h=await host(t);await h.f.start();h.idle=false;await h.emit("agent_start");
  await h.f.call(["loop","add","timer"],{...h.target,interval:1,message:"tick"});h.f.clock+=1000;
  const queued=await h.f.call(["loop","tick","timer"],h.target);await h.frame(queued);
  assert.equal(h.sends.length,1);assert.equal(h.sends[0].options.deliverAs,"followUp");
  h.f.events=[event()];assert.equal((await h.f.call(["eyes","observe"],h.target)).events.length,0);
});

it("operator resume reconciles the active Pi receiver and submits its retained wake", async t => {
  const h = await host(t); await h.f.start(); h.f.events = [event()];
  const first = await h.f.call(["eyes", "observe"], h.target);
  await h.f.call(["delivery", "uncertain"], h.target);
  await h.commands.get("eyes").handler("resume quota-verified", h.ctx);
  assert.equal(h.sends.length, 1);
  const receiver = h.f.state.targets["pi:session1"];
  assert.equal(receiver.status, "waiting");
  assert.notEqual(receiver.attempt.id, first.events[0].id);
  await h.emit("message_start", {message: {role: "user", content: h.sends[0].text}});
  assert.equal(h.f.state.targets["pi:session1"].status, "accepted");
});

it("a report-only manager exposes no manual ACK and refuses direct attempts before the CLI", async t => {
  const h = await host(t, {ACE_EYES_REPORTS_ONLY:"1"});
  const tool = h.tools.get("ace_eyes");
  assert.deepEqual(tool.parameters.properties.action.enum, ["observe", "status", "process-reports"]);
  assert.deepEqual(Object.keys(tool.parameters.properties), ["action", "filter"]);
  const before = h.calls.length;
  await assert.rejects(tool.execute("tool", {action:"ack", id:"worktree:shared#2"}, null, null, h.ctx), /refused/);
  assert.equal(h.calls.length, before);
});

it("explicit tool observation presents status without creating an undeliverable wake", async t => {
  const h = await host(t); await h.f.start(); h.f.events = [event()];
  const tool = h.tools.get("ace_eyes");
  const result = await tool.execute("tool", {action: "observe"}, null, null, h.ctx);
  assert.match(result.content[0].text, /t1/);
  assert.equal(h.f.state.targets["pi:session1"].status, "accepted");
  assert.equal(h.sends.length, 0);
  await tool.execute("tool", {action: "ack", id: "t1"}, null, null, h.ctx);
  assert.equal(Object.keys(h.f.state.eyes.pending).length, 0);
});

import { createHash } from "node:crypto";
const sha = text => createHash("sha256").update(text).digest("hex");
function report(revision = "b", key = "a") {
  const text = "[HITL report success] Done (case event1)\n- ✓";
  const token = sha(key.repeat(64) + ":" + revision.repeat(64));
  const row = { ...event(revision), key: key.repeat(64), type: "report", terminal_receipt: sha(token + ":" + text) };
  return { text, wire: `[ace-hitl:v1:${token}]\n${text}`, row };
}

async function terminalTurn(h, wire, stopReason = "stop", aborted = false) {
  const transformed = await h.emit("input", {source:"interactive", text:wire});
  await h.emit("agent_start");
  const content = transformed?.text ?? wire;
  await h.emit("message_start", {message:{role:"user", content:[{type:"text", text:content}]}});
  await h.emit("message_end", {message:{role:"assistant", stopReason}});
  await h.emit("agent_settled",{aborted});
  return content;
}

it("one successful terminal turn suppresses only the same Eyes delivery, even before first observation", async t => {
  const h = await host(t); await h.f.start({maxWakesPerHour:1});
  const direct = report();
  const content = await terminalTurn(h, direct.wire);
  h.f.events = [direct.row];
  const observe = async () => h.frame(await h.f.call(["eyes","observe"],h.target));
  await observe(); await observe();
  assert.equal(h.sends.length, 0);
  assert.equal(content, direct.text);
  assert.equal(h.f.state.eyes.window.wakes, 0);
  assert.equal(Object.keys(h.f.state.eyes.pending).length, 1);
  assert.deepEqual(h.f.state.eyes.acknowledged, {});
  await assert.rejects(h.f.call(["eyes","ack","event1"],h.target), /presented/);
  h.f.events = [report("c").row];
  await observe();
  assert.equal(h.sends.length, 1);
  assert.equal(h.f.state.eyes.window.wakes, 1);
});

it("an already observed terminal revision stays pending and cannot hide other owners, sources or sessions",async t=>{
  const h = await host(t); await h.f.start();
  const direct = report(), other = report("b","d");
  h.f.events = [direct.row, other.row];
  await h.emit("agent_start");
  await h.f.call(["eyes","observe"],h.target);
  await terminalTurn(h,direct.wire);
  const next = await h.f.call(["eyes","observe"],h.target);
  assert.equal(next.events.length,1);
  assert.deepEqual(h.f.state.targets[h.target.target].attempt.revisions,[[other.row.key,other.row.revision]]);
  assert.equal(next.summary.pending,2);
  const second = {target:"pi:second"};
  await h.f.call(["delivery","ready"],second);
  assert.equal((await h.f.call(["eyes","observe"],second)).events.length,1);
  assert.equal(h.f.state.targets[second.target].attempt.revisions.length,2);
});

it("abort, failed inference, changed message or untagged HITL never suppress a wake",async t=>{
  const direct = report();
  for (const [wire,reason,aborted] of [[direct.wire,"error"],[direct.wire,"length"],[direct.wire,"stop",true],
    [direct.text,"stop"],[direct.wire + " edited","stop"]]) {
    const h = await host(t); await h.f.start(); h.f.events = [direct.row];
    await terminalTurn(h,wire,reason,aborted);
    assert.equal((await h.f.call(["eyes","observe"],h.target)).events.length,1);
  }
});

it("a failed observation retains a receipt until recovery, including reload and a mixed backlog",async t=>{
  const h = await host(t); await h.f.start();
  const direct = report();
  await terminalTurn(h,direct.wire);
  h.f.unavailable = true;
  await assert.rejects(h.f.call(["eyes","observe"],h.target), /unavailable/);
  h.f.unavailable = false;
  await h.emit("session_tree");
  const task = {...event(), key:"e".repeat(64), terminal_receipt:direct.row.terminal_receipt};
  h.f.events = [task,direct.row];
  const result = await h.f.call(["eyes","observe"],h.target);
  assert.equal(result.events.length,1);
  assert.deepEqual(h.f.state.targets[h.target.target].attempt.revisions,[[task.key,task.revision]]);
  assert.equal(result.summary.pending,2);
  assert.equal(result.summary.wakes,1);
});

it("unconsumed input, forged body, invalid or expired settlement leaves notification available",async t=>{
  for (const mode of ["unconsumed","forged","invalid","expired"]) {
    const h = await host(t); await h.f.start();
    const direct = report();
    if (mode === "unconsumed") {
      await h.emit("input",{source:"interactive",text:direct.wire});
      await terminalTurn(h,"unrelated user");
    } else if (mode === "invalid") {
      await assert.rejects(h.f.call(["delivery","settle","oops"],h.target),/Invalid terminal/);
      await assert.rejects(h.f.call(["delivery","settle",direct.row.terminal_receipt]),/Invalid terminal/);
    } else {
      await terminalTurn(h,mode === "forged" ? direct.wire.replace("Done","Changed") : direct.wire);
      h.f.clock += 3600001;
    }
    h.f.events = [direct.row];
    assert.equal((await h.f.call(["eyes","observe"],h.target)).events.length,1);
  }
});

async function startEyesTurn(h, rows) {
  h.f.events = rows;
  const result = await h.f.call(["eyes","observe"],h.target);
  await h.frame(result);
  assert.equal(h.sends.length,1);
  await h.emit("agent_start");
  await h.emit("message_start",{message:{role:"user",content:h.sends[0].text}});
}

async function finishTurn(h, stopReason = "stop", aborted = false) {
  await h.emit("message_end",{message:{role:"assistant",stopReason}});
  await h.emit("agent_settled",{aborted});
}

it("a late terminal replay of a successful Eyes presentation is handled without submitting a Pi prompt",async t=>{
  const h = await host(t); await h.f.start();
  const first = report();
  await startEyesTurn(h,[first.row]); await finishTurn(h);
  for (const replay of [false,true]) {
    if (replay) await h.emit("session_tree");
    assert.deepEqual(await h.emit("input",{source:"interactive",text:first.wire}), {action:"handled"});
  }
  assert.equal(h.f.state.eyes.pending[first.row.key].revision,first.row.revision);
  assert.deepEqual(h.f.state.eyes.acknowledged,{});
  assert.equal((await h.emit("input",{source:"interactive",text:report("c").wire})).action,"transform");
});

it("in-flight terminal duplicates await actual success and remain eligible on error or abort",async t=>{
  for (const [stop,aborted] of [["stop",false],["error",false],["stop",true]]) {
    const h = await host(t); await h.f.start();
    const first = report();
    await startEyesTurn(h,[first.row]);
    let finished = false;
    const input = h.emit("input",{source:"interactive",text:first.wire}).then(value=>{finished=true;return value;});
    await h.flush();
    const premature = finished;
    await finishTurn(h,stop,aborted);
    assert.equal(premature,false);
    assert.equal((await input).action, stop==="stop" && !aborted ? "handled" : "transform");
    assert.deepEqual(h.f.state.eyes.acknowledged,{});
  }
});

it("omitted Eyes rows and changed terminal content never count as a successful presentation",async t=>{
  const h = await host(t); await h.f.start();
  const rows = [..."abcdef012345"].map(k=>report("b",k));
  await startEyesTurn(h,rows.map(value=>value.row)); await finishTurn(h);
  const presented = new Map(h.f.state.targets[h.target.target].presented);
  const hidden = rows.find(r=>!presented.has(r.row.key));
  assert.ok(hidden);
  assert.equal((await h.emit("input",{source:"interactive",text:hidden.wire})).action,"transform");
  assert.equal((await h.emit("input",{source:"interactive",text:rows[0].wire + " Extra"})).action,"transform");
});

it("a stale Eyes frame cannot repeat a direct turn or hide its unrelated backlog",async t=>{
  const h = await host(t); await h.f.start();
  const first = report(), other = report("b","d");
  h.f.events = [first.row,other.row];
  const frame = await h.f.call(["eyes","observe"],h.target);
  await terminalTurn(h,first.wire);
  await h.frame(frame);
  assert.equal(h.sends.length,0);
  const retry = await h.f.call(["eyes","observe"],h.target);
  assert.deepEqual(retry.events[0].receipts,[other.row.terminal_receipt]);
  assert.deepEqual(h.f.state.eyes.acknowledged,{});
});

it("another terminal copy waits for consumption and a successful settlement",async t=>{
  const h = await host(t); await h.f.start();
  const first = report(), input = {source:"interactive",text:first.wire};
  assert.equal((await h.emit("input",input)).action,"transform");
  const duplicate = h.emit("input",input);
  await h.emit("agent_start");
  await h.emit("message_start",{message:{role:"user",content:first.text}});
  await finishTurn(h);
  assert.equal((await duplicate).action,"handled");
  assert.equal((await h.emit("input",input)).action,"handled");
  assert.deepEqual(h.f.state.eyes.acknowledged,{});
});

it("a refused or uncertain Eyes send cannot suppress terminal recovery",async t=>{
  for (const mode of ["reject","uncertain"]) {
    const h = await host(t); await h.f.start();
    const first = report();
    h.f.events = [first.row];
    Object.defineProperty(h,"reject",{get(){
      if (mode==="uncertain") throw new Error("transport lost");
      return true;
    }});
    await h.frame(await h.f.call(["eyes","observe"],h.target));
    assert.equal((await h.emit("input",{source:"interactive",text:first.wire})).action,"transform");
    assert.deepEqual(h.f.state.eyes.acknowledged,{});
  }
});

const firstPrompt = "Begin your first turn now.\nObserve before dispatch.";
it("a managed startup observes pending work without racing Herdr or spending wake allowance", async t => {
  const h = await host(t, {ACE_OVERSEER_FIRST_PROMPT:firstPrompt}, async (f, env) => {
    fs.mkdirSync(f.cwd + "/.ace-local/overseer", {recursive:true});
    env.ACE_OVERSEER_EYES_CONFIG = f.cwd + "/.ace-local/overseer/eyes.json";
    fs.writeFileSync(env.ACE_OVERSEER_EYES_CONFIG, JSON.stringify({recipient:f.actor}));
    f.events = [event()];
    await f.start();
    await f.confirm(await f.call(["eyes","observe"]));
    f.events = [];
  });
  const {f,target} = h;
  const assertHeld = async () => {
    const owner = f.state.targets[target.target];
    assert.equal(owner.ready, false);
    assert.equal(owner.queueReady, false);
    assert.equal((await f.call(["delivery","drain"],target)).events.length, 0);
    assert.equal((await f.call(["eyes","observe"],target)).events.length, 0);
    assert.equal(f.state.eyes.window.wakes, 1);
    assert.equal(h.sends.length, 0);
  };
  assert.equal(h.entries[0].data.process.pid, process.pid);
  assert.equal(f.observations, 3);
  assert.equal(Object.keys(f.state.eyes.pending).length, 1);
  await assertHeld();
  await h.emit("input",{source:"interactive",text:firstPrompt});
  await h.emit("agent_start");
  await f.call(["loop","add","timer"],{...target,interval:1,message:"tick"});
  f.clock += 1000;
  assert.equal((await f.call(["loop","tick","timer"],target)).events.length, 0);
  await h.emit("session_before_compact",{reason:"manual"});
  await h.emit("session_compact_failed");
  await h.emit("agent_settled");
  await assertHeld();
  h.refuseSettlement = true;
  await assert.rejects(terminalTurn(h,firstPrompt), /settlement refused/);
  h.refuseSettlement = false;
  await terminalTurn(h,firstPrompt,"stop",true);
  await terminalTurn(h,firstPrompt,"error");
  await terminalTurn(h,firstPrompt + " extra");
  await assertHeld();
  assert.ok(!h.calls.some(argv => argv.includes("ready") || argv.includes("active") || argv.includes("settle")));
  await h.emit("agent_start");
  await h.emit("message_start",{message:{role:"user",content:firstPrompt}});
  await h.emit("message_end",{message:{role:"assistant",stopReason:"stop"}});
  await assertHeld();
  await h.emit("agent_settled",{aborted:false});
  const wake = await f.call(["eyes","observe"],target);
  await h.frame(wake);
  assert.equal(h.sends.length, 1);
  await terminalTurn(h,h.sends[0].text);
  assert.equal((await f.call(["eyes","observe"],target)).events.length, 0);
  assert.equal((await f.call(["delivery","drain"],target)).events.length, 1);
  assert.deepEqual(f.state.eyes.acknowledged, {});
});

it("direct receipts remain deduplicated across a managed startup", async t => {
  const h = await host(t,{ACE_OVERSEER_FIRST_PROMPT:firstPrompt});
  const direct = report();
  await h.f.start();
  await terminalTurn(h,direct.wire);
  assert.equal(h.f.state.targets[h.target.target].ready,false);
  await terminalTurn(h,firstPrompt);
  h.f.events = [direct.row];
  assert.equal((await h.f.call(["eyes","observe"],h.target)).events.length,0);
  h.f.events = [report("c").row];
  assert.equal((await h.f.call(["eyes","observe"],h.target)).events.length,1);
});

it("a queued follow-up cannot erase or manufacture first-prompt success before common settlement", async t => {
  for (const [first, reason, aborted, ready] of [
    [firstPrompt, "stop", false, true],
    [firstPrompt, "stop", true, false],
    [firstPrompt, "error", false, false],
    [firstPrompt, "toolUse", false, false],
    ["unrelated", "stop", false, false],
  ]) {
    const h = await host(t, {ACE_OVERSEER_FIRST_PROMPT:firstPrompt});
    const delivery = () => h.f.state.targets[h.target.target];
    const check = expected => assert.deepEqual([delivery().ready, delivery().queueReady], [expected, expected]);
    for (const [content, stopReason] of [[first, reason], ["urgent update", "stop"]]) {
      await h.emit("agent_start");
      await h.emit("message_start", {message:{role:"user", content}});
      await h.emit("message_end", {message:{role:"assistant", stopReason}});
      check(false);
    }
    await h.emit("agent_settled", {aborted});
    check(ready);
    await terminalTurn(h, "another turn");
    check(ready);
    assert.equal(h.sends.length, 0);
  }
});
