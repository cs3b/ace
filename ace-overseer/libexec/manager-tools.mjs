import net from 'node:net'

const taskLookup = 'For an overseer-task wake, call {"action":"intake","id":"<manager id from Eyes>"} afresh. Omit page and revision. Never scan history for that id.'

export default function install(pi) {
  const tools = ['ace_eyes','ace_manage']
  pi.on('session_start',()=>pi.setActiveTools(tools))
  pi.on('tool_call',event=>{
    if (!tools.includes(event.toolName)) return {block:true,reason:'Manager tool denied'}
  })
  pi.on('user_bash',()=>({result:{output:'Manager shell denied',exitCode:1,cancelled:false,truncated:false}}))
  pi.registerTool({name:'ace_manage',label:'Coordinate',
    description:taskLookup+' Use read only for HITL events. Delegate or hand off using the id and revision of the eligible task. Send questions or reports to the Captain.',
    parameters:{type:'object',additionalProperties:false,required:['action'],properties:{
      action:{type:'string',enum:['intake','read','delegate','handoff','question','report']},
      page:{type:'integer',minimum:0,maximum:999,description:'Optional zero-based intake history page, only without id. The first page is 0.'},
      id:{type:'string',description:'Use the overseer-task id for targeted intake. Use a HITL event id for read.'},
      revision:{type:'string',description:'Copy from fresh intake for read, delegate or handoff only.'},
      text:{type:'string'}}},
    execute:(_id,args)=>new Promise(resolve=>{
      if (Object.hasOwn(args,'watch')) return resolve({content:[{type:'text',text:'Operation refused'}]})
      const socket=net.connect('/run/manager')
      let reply=''
      socket.setEncoding('utf8')
      socket.on('error',()=>socket.destroy())
      socket.on('data',chunk=>{reply+=chunk})
      const unconfirmed = args.action === 'read'
        ? 'Read unconfirmed. Only HITL events support read. '+taskLookup
        : 'Operation unconfirmed. Reconcile with intake before retrying.'
      socket.on('close',()=>resolve({content:[{type:'text',text:reply || unconfirmed}]}))
      socket.write(JSON.stringify(args)+'\n')
    })})
}
