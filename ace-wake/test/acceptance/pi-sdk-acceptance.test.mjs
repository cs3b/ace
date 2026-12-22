// Installed-artifact acceptance for ace-wake on the real Pi runtime.
//
// Requires PI_PKG_ROOT (pi-coding-agent package dir) and EXT_PATH (the
// published ace-wake entrypoint). The pi integration feat harness invokes
// this suite with EXT_PATH pointing at the single published copy under
// ace-wake/handbook/extensions/ace-wake/index.js — the artifact the pi
// projection deploys — proving that artifact, not the test source tree,
// wakes idle and busy agents through queued user messages with no external
// timer or service.
import * as assert from "node:assert/strict";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { createRequire } from "node:module";
import { createHash } from "node:crypto";
import { pathToFileURL } from "node:url";
import { describe, it } from "node:test";

const PI_PKG_ROOT = process.env.PI_PKG_ROOT;
const EXT_PATH = process.env.EXT_PATH;

if (!PI_PKG_ROOT || !EXT_PATH) {
  // Env-gated acceptance: the default suite (`node --test test/*.test.mjs`)
  // must pass in a bare checkout, so a missing environment skips this file
  // instead of failing it. The pi integration feat harness runs it with both
  // variables set (see ace-handbook-integration-pi/test/feat).
  console.log("skip: pi-sdk acceptance requires PI_PKG_ROOT and EXT_PATH");
  process.exit(0);
}

const { createAgentSession, DefaultResourceLoader, ModelRuntime, SessionManager, SettingsManager } =
  await import(pathToFileURL(path.join(PI_PKG_ROOT, "dist", "index.js")).href);
const sdkRequire = createRequire(path.join(PI_PKG_ROOT, "package.json"));
const dependencyEntry = (name, entry) => {
  const found = sdkRequire.resolve.paths(name).map(root => path.join(root, name, entry)).find(file => fs.existsSync(file));
  if (!found) throw new Error(`SDK dependency missing: ${name}/${entry}`);
  return pathToFileURL(found).href;
};
const { createAssistantMessageEventStream } = await import(dependencyEntry("@earendil-works/pi-ai", "dist/index.js"));
const { Type } = await import(dependencyEntry("typebox", "build/index.mjs"));

/**
 * Scripted fake model stream handler: each stream request consumes the next
 * scripted response. Responses: {kind: "text", text} or {kind: "tool",
 * toolName}. Unscripted requests answer with plain text "ack".
 */
function streamHandler(script) {
  return (_model, _context, _options) => {
    const response = script.length > 0 ? script.shift() : { kind: "text", text: "ack" };
        const stream = createAssistantMessageEventStream();
        const base = {
          role: "assistant",
          api: "wake-test-api",
          provider: "wake-test",
          model: "wake-model",
          usage: { input: 1, output: 1, cacheRead: 0, cacheWrite: 0, totalTokens: 2, cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0 } },
          stopReason: "stop",
          timestamp: Date.now(),
        };
        if (response.kind === "tool") {
          const toolCall = { type: "toolCall", id: `call-${Date.now()}-${Math.random()}`, name: response.toolName, arguments: response.arguments || {} };
          const withCall = { ...base, content: [toolCall], stopReason: "toolUse" };
          stream.push({ type: "start", partial: { ...base, content: [] } });
          stream.push({ type: "toolcall_start", contentIndex: 0, partial: withCall });
          stream.push({ type: "toolcall_end", contentIndex: 0, toolCall, partial: withCall });
          stream.push({ type: "done", reason: "toolUse", message: withCall });
          return stream;
        }
        const empty = { ...base, content: [] };
        const withText = { ...base, content: [{ type: "text", text: response.text }] };
        stream.push({ type: "start", partial: empty });
        stream.push({ type: "text_start", contentIndex: 0, partial: empty });
        stream.push({ type: "text_delta", contentIndex: 0, delta: response.text, partial: withText });
        stream.push({ type: "text_end", contentIndex: 0, content: response.text, partial: withText });
        stream.push({ type: "done", reason: "stop", message: withText });
        return stream;
  };
}

/**
 * Start a hermetic SDK session with the projected ace-wake extension loaded
 * the way pi loads project extensions.
 *
 * `autoDiscover` omits additionalExtensionPaths so discovery must find the
 * extension from the project `.pi/extensions/` directory on its own — the
 * installed behavior a real `pi` session relies on.
 */
async function startWakeSession({ script = [], extraFactories = [], extraTools = [], autoDiscover = false, loadProjected = true } = {}) {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "wake-accept-"));
  const cwd = path.join(tmp, "project");
  const agentDir = path.join(tmp, "agent");
  fs.mkdirSync(cwd, { recursive: true });
  fs.mkdirSync(agentDir, { recursive: true });
  fs.writeFileSync(
    path.join(agentDir, "models.json"),
    JSON.stringify({
      providers: {
        "wake-test": {
          baseUrl: "http://127.0.0.1:9",
          api: "wake-test-api",
          apiKey: "acceptance-key",
          models: [{ id: "wake-model", name: "Wake Model", input: ["text"], contextWindow: 32000, maxTokens: 1024 }],
        },
      },
    }),
  );

  if (autoDiscover) {
    // Project the extension the way `ace-handbook sync` would so discovery
    // must find it from the project directory on its own.
    fs.cpSync(path.dirname(EXT_PATH), path.join(cwd, ".pi", "extensions", "ace-wake"), { recursive: true });
    if (!fs.existsSync(path.join(cwd, ".pi", "extensions", "ace-wake", "index.js"))) {
      throw new Error("projection for auto-discovery is missing ace-wake/index.js");
    }
  }

  const previousPath=process.env.PATH;
  const bin=path.join(cwd,"bin");fs.mkdirSync(bin);
  fs.writeFileSync(path.join(cwd,"observation.json"),JSON.stringify({schema:"ace.hitl.observation/v1",events:[],sources:{tasks:{status:"ok"}}}));
  fs.writeFileSync(path.join(cwd,"eyes.json"),JSON.stringify({intervalSeconds:1,maxObservationsPerHour:3600}));
  fs.writeFileSync(path.join(bin,"ace-overseer"),`#!/usr/bin/env node
const fs=require("node:fs");process.stdout.write(fs.readFileSync("observation.json","utf8"));
`,{mode:0o700});
  process.env.PATH=bin+path.delimiter+previousPath;
  const calls={count:0};
  const resourceLoader = new DefaultResourceLoader({
    cwd,
    agentDir,
    additionalExtensionPaths: autoDiscover || !loadProjected ? [] : [EXT_PATH],
    extensionFactories: [...extraFactories],
  });
  await resourceLoader.reload();

  const modelRuntime = await ModelRuntime.create({
    authPath: path.join(agentDir, "auth.json"),
    modelsPath: path.join(agentDir, "models.json"),
  });
  // Register the scripted stream handler directly on the runtime: registering
  // it from an extension factory is queued until the runner binds its
  // context, which races an immediate first model call.
  modelRuntime.registerProvider("wake-test", {
    name: "Wake Test",
    api: "wake-test-api",
    streamSimple: (...args) => { calls.count++; return streamHandler(script)(...args); },
  });
  const model = modelRuntime.getModel("wake-test", "wake-model");
  if (!model) {
    throw new Error("wake-test/wake-model was not registered");
  }

  const { session } = await createAgentSession({
    cwd,
    agentDir,
    model,
    modelRuntime,
    resourceLoader,
    sessionManager: SessionManager.inMemory(cwd),
    settingsManager: SettingsManager.inMemory({ compaction: { enabled: false } }),
    customTools: extraTools,
  });

  // SDK command contexts have no-op reload unless the host binds it.
  // Exercise the actual replacement lifecycle used by interactive Pi.
  await session.bindExtensions({commandContextActions:{reload:()=>session.reload()}});

  return {
    session,
    cwd,
    calls,
    cleanup: async () => {
      // SDK dispose invalidates contexts but does not emit the host's shutdown
      // event. Exercise that real lifecycle before disposing the test object.
      await session.extensionRunner.emit({type:"session_shutdown",reason:"exit"});
      session.dispose();
      const state=path.join(cwd,".ace-local/wake",`pi-${session.sessionManager.getSessionId()}`,"state.json");
      await waitFor(()=>{try{return !JSON.parse(fs.readFileSync(state,"utf8")).runner;}catch{return true;}},{timeoutMs:5000});
      process.env.PATH=previousPath;
      fs.rmSync(tmp,{recursive:true,force:true});
    },
  };
}

async function waitFor(predicate, { timeoutMs = 10_000, stepMs = 100 } = {}) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    const value = predicate();
    if (value) {
      return value;
    }
    await new Promise((resolve) => setTimeout(resolve, stepMs));
  }
  return undefined;
}

function userTextsOf(session) {
  return session.messages
    .filter((message) => message.role === "user")
    .map((message) => (message.content ?? []).map((part) => part.text ?? "").join(""));
}

function wakeTexts(session) {
  return userTextsOf(session).filter((text) => text.includes("[ace-wake "));
}

function lastWakeMessage(session) {
  return session.messages.findLast(
    (message) => message.role === "user" && (message.content ?? []).some((part) => (part.text ?? "").includes("[ace-wake ")),
  );
}

// These are in-memory SDK tests with a scripted provider. No real provider,
// commissioned agent, model key or Lab session is started.
describe("ace-watch Pi adapter on real SDK with offline provider",{timeout:60000},()=>{
  it("executes the real SDK tool schema with compact text and metadata",async()=>{
    const h=await startWakeSession({script:[{kind:"tool",toolName:"ace_eyes",arguments:{action:"status"}},{kind:"text",text:"done"}]});
    try{
      await h.session.prompt("inspect eyes");
      const result=h.session.messages.find(m=>m.role==="toolResult" && m.toolName==="ace_eyes");
      assert.ok(result);assert.ok(Buffer.byteLength(JSON.stringify({content:result.content,details:result.details}))<3072);
      assert.doesNotMatch(JSON.stringify(result.details),/[a-f0-9]{64}/);
    }finally{await h.cleanup();}
  });
  it("starts the CLI-backed adapter, persists only its binding and keeps normal conversation usable",async()=>{
    const h=await startWakeSession();try{
      await h.session.prompt("ordinary user message");
      assert.equal(h.calls.count,1);
      const branch=h.session.sessionManager.getBranch();
      assert.ok(branch.some(e=>e.customType==="ace-wake-eyes-binding" && e.data.statePath));
      assert.equal(branch.filter(e=>e.customType==="ace-wake-eyes" || e.customType==="ace-wake").length,0);
    }finally{await h.cleanup();}
  });
  it("detects one real file change, confirms actual SDK consumption and stays quiet on identical bytes",async()=>{
    const h=await startWakeSession();try{
      const file=path.join(h.cwd,"watched.txt");fs.writeFileSync(file,"before");
      await h.session.prompt('/watch add source --path watched.txt --message "Inspect source"');
      fs.writeFileSync(file,"after");
      assert.ok(await waitFor(()=>wakeTexts(h.session).length===1),"one CLI event must reach the SDK");
      await waitFor(()=>h.session.isIdle);
      const before=h.calls.count;fs.writeFileSync(file,"after");
      await new Promise(r=>setTimeout(r,800));
      assert.equal(wakeTexts(h.session).length,1);assert.equal(h.calls.count,before);
      await h.session.prompt("/watch remove source");
    }finally{await h.cleanup();}
  });
  it("runs a real timer and cancels it through the public command with no duplicate runner on reload",async()=>{
    const h=await startWakeSession({autoDiscover:true});try{
      await h.session.prompt("/loop add timer --interval 0.5 --message tick");
      assert.ok(await waitFor(()=>wakeTexts(h.session).length>0));
      await h.session.prompt("/loop remove timer");await waitFor(()=>h.session.isIdle);
      await h.session.reload();
      const before=wakeTexts(h.session).length;await new Promise(r=>setTimeout(r,800));
      assert.equal(wakeTexts(h.session).length,before);
    }finally{await h.cleanup();}
  });
  it("settles a direct HITL prompt once and wakes only for a later semantic revision",async()=>{
    const h = await startWakeSession();
    try {
      const hash = value => createHash("sha256").update(value).digest("hex");
      const key = "a".repeat(64), revision = "b".repeat(64);
      const text = "[HITL report success] Done (case event1)\n- ✓";
      const token = hash(key + ":" + revision);
      const row = {key,revision,id:"event1",type:"report",status:"recorded",result:"success",
        terminal_receipt:hash(token + ":" + text)};
      const state = path.join(h.cwd, ".ace-local/wake", "pi-" + h.session.sessionManager.getSessionId(), "state.json");
      const eyes = () => JSON.parse(fs.readFileSync(state, "utf8")).eyes;
      const observe = event => fs.writeFileSync(path.join(h.cwd,"observation.json"),JSON.stringify({
        schema:"ace.hitl.observation/v1",events:[event],sources:{hitl:{status:"ok"}}}));
      await h.session.prompt("/eyes start eyes.json");
      await h.session.prompt(`[ace-hitl:v1:${token}]\n${text}`);
      assert.deepEqual(userTextsOf(h.session), [text]);
      assert.equal(h.calls.count,1);
      const before = eyes().window.count;
      observe(row);
      assert.ok(await waitFor(()=>eyes().window.count >= before + 3 && eyes().pending[key]));
      assert.equal(h.calls.count,1);
      assert.equal(eyes().window.wakes,0);
      assert.equal(eyes().acknowledged[key],undefined);
      const next = "c".repeat(64);
      observe({...row,revision:next,terminal_receipt:hash(hash(key+":"+next)+":"+text)});
      assert.ok(await waitFor(()=>h.calls.count === 2 && h.session.isIdle));
      assert.equal(eyes().window.wakes,1);
      assert.equal(eyes().pending[key].revision,next);
      assert.equal(eyes().acknowledged[key],undefined);
      console.log("ACE_WATCH_EVIDENCE "+JSON.stringify({kind:"terminal-hitl",direct:1,
        extraOnUnchanged:0,changed:1,providerCalls:h.calls.count,externalModelCalls:0}));
    } finally {await h.cleanup();}
  });
  it("holds busy and late terminal replays until the matching Eyes turn settles",async()=>{
    let release, blocked = false;
    const gate = new Promise(resolve => { release = resolve; });
    const h = await startWakeSession({extraFactories:[pi=>{
      pi.on("message_end",async event=>{
        if (!blocked && event.message.role==="assistant") { blocked=true; await gate; }
      });
    }]});
    try {
      const hash = value => createHash("sha256").update(value).digest("hex");
      const key = "a".repeat(64), revision = "b".repeat(64);
      const text = "[HITL report success] Done (case event1)\n- ✓";
      const token = hash(key + ":" + revision);
      const row = {key,revision,id:"event1",type:"report",status:"recorded",result:"success",
        terminal_receipt:hash(token + ":" + text)};
      const state = path.join(h.cwd, ".ace-local/wake", "pi-" + h.session.sessionManager.getSessionId(), "state.json");
      const eyes = () => JSON.parse(fs.readFileSync(state, "utf8")).eyes;
      const observe = event => fs.writeFileSync(path.join(h.cwd,"observation.json"),JSON.stringify({
        schema:"ace.hitl.observation/v1",events:[event],sources:{hitl:{status:"ok"}}}));
      await h.session.prompt("/eyes start eyes.json");
      const wire = `[ace-hitl:v1:${token}]\n${text}`;
      observe(row);
      assert.ok(await waitFor(()=>blocked));
      const submit = text => new Promise((resolve,reject) => {
        h.session.prompt(text,{streamingBehavior:"followUp",preflightResult:resolve}).catch(reject);
      });
      const busy = submit(wire);
      release();
      assert.equal(await busy,"handled");
      assert.ok(await waitFor(()=>h.session.isIdle));
      assert.equal(await submit(wire),"handled");
      assert.equal(userTextsOf(h.session).length,1);
      assert.equal(h.calls.count,1);
      assert.equal(eyes().window.wakes,1);
      assert.equal(eyes().acknowledged[key],undefined);
      const next = hash(key + ":" + "c".repeat(64));
      assert.equal(await submit(`[ace-hitl:v1:${next}]\n${text}`),"started");
      assert.ok(await waitFor(()=>h.calls.count === 2 && h.session.isIdle));
      assert.equal(h.calls.count,2);
      assert.equal(eyes().acknowledged[key],undefined);
      console.log("ACE_WATCH_EVIDENCE "+JSON.stringify({kind:"eyes-first",eyes:1,
        extraOnBusyAndLateReplay:0,changed:1,providerCalls:h.calls.count,externalModelCalls:0}));
    } finally {release();await h.cleanup();}
  });
  it("observes empty Eyes without a provider call, then delivers exactly one concise semantic change",async()=>{
    const h=await startWakeSession();try{
      await h.session.prompt("/eyes start eyes.json");
      await new Promise(r=>setTimeout(r,1200));assert.equal(h.calls.count,0);
      const row={key:"a".repeat(64),revision:"b".repeat(64),id:"event1",source_id:"t1",type:"task",status:"failed"};
      fs.writeFileSync(path.join(h.cwd,"observation.json"),JSON.stringify({schema:"ace.hitl.observation/v1",events:[row],sources:{tasks:{status:"ok"}}}));
      const eyesMessages=()=>h.session.messages.filter(message=>message.role==="user" &&
        (message.content??[]).some(part=>part.text?.includes("[ace-eyes]")));
      assert.ok(await waitFor(()=>h.calls.count===1 && h.session.isIdle));
      assert.equal(eyesMessages().length,1);
      await new Promise(r=>setTimeout(r,1200));assert.equal(h.calls.count,1);
      assert.equal(eyesMessages().length,1);
      const message=eyesMessages()[0], wake=message.content.map(part=>part.text??"").join("");
      assert.ok(Buffer.byteLength(wake)<=2048);assert.doesNotMatch(wake,/[a-f0-9]{64}/);
      await h.session.prompt("/eyes status");await h.session.prompt("/eyes ack t1");
      await new Promise(r=>setTimeout(r,1200));assert.equal(h.calls.count,1);
      fs.writeFileSync(path.join(h.cwd,"observation.json"),JSON.stringify({schema:"ace.hitl.observation/v1",
        events:[{...row,revision:"c".repeat(64),status:"blocked"}],sources:{tasks:{status:"ok"}}}));
      assert.ok(await waitFor(()=>h.calls.count===2 && h.session.isIdle));
      assert.equal(eyesMessages().length,2);
      await new Promise(r=>setTimeout(r,1200));assert.equal(h.calls.count,2);
      assert.equal(eyesMessages().length,2);
      console.log("ACE_WATCH_EVIDENCE "+JSON.stringify({kind:"real-sdk-offline-provider",unchanged:{reports:0,providerCalls:0},
        change:{reports:1,providerCalls:1,textBytes:Buffer.byteLength(wake),messageBytes:Buffer.byteLength(JSON.stringify(message))},
        repeat:{reports:0,providerCalls:0},newFailure:{reports:1,providerCalls:1},externalModelCalls:0}));
    }finally{await h.cleanup();}
  });
});
