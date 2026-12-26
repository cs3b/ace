import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { command } from "../libexec/ace-watch/command.js";

export function fixture() {
  const cwd = fs.mkdtempSync(path.join(os.tmpdir(), "wake-core-"));
  let snapshot = null;
  const f = { cwd, actor: "self", clock: 1000000, events: [], sources: {tasks:{status:"ok"}}, observations: 0,
    receipt: {dry_run:false,counts:{success:0},outcomes:[]},
    get state() { return snapshot; },
    async call(args, options = {}, input) {
      return command({actor:f.actor,cwd,path:path.join(cwd,`.ace-local/wake/${f.actor}/state.json`),
        snapshot,args,options:{target:"terminal",json:true,...options},input,
        ...(options.pid ? {process:{pid:options.pid,uid:process.getuid(),started_at:"linux:01234567-89ab-cdef-0123-456789abcdef:1"}} : {})},
      state => {snapshot=structuredClone(state);}, {
        now:()=>f.clock,
        observe:async()=>{ f.observations++; if(f.unavailable)throw new Error("private source error");
          return {schema:"ace.hitl.observation/v1",events:f.events,settled:f.settled,sources:f.sources}; },
        processReports:async()=>f.receipt,
      });
    },
    async start(config = {}) {
      const file=path.join(cwd,"eyes.json");fs.writeFileSync(file,JSON.stringify(config));
      return f.call(["eyes","start"],{config:file});
    },
    async confirm(result, options = {}) {
      for(const e of result.events)await f.call(["delivery","confirm",e.id],options);
      await f.call(["delivery","settle"],options);
    },
    close:()=>fs.rmSync(cwd,{recursive:true,force:true}),
  };
  return f;
}
export const event = (revision="b",status="pending") => ({key:"a".repeat(64),revision:revision.repeat(64),id:"event1",type:"task",source_id:"t1",status});
