import net from 'node:net'

export default function install(pi) {
  const tools = ['ace_eyes','ace_manage']
  pi.on('session_start',()=>pi.setActiveTools(tools))
  pi.on('tool_call',event=>{
    if (!tools.includes(event.toolName)) return {block:true,reason:'Manager tool denied'}
  })
  pi.on('user_bash',()=>({result:{output:'Manager shell denied',exitCode:1,cancelled:false,truncated:false}}))
  pi.registerTool({name:'ace_manage',label:'Coordinate',
    description:'List current intake, read an exact HITL revision, delegate or hand off an eligible manager revision, or send a question or report to the Captain.',
    parameters:{type:'object',additionalProperties:false,required:['action'],properties:{
      action:{type:'string',enum:['intake','read','delegate','handoff','question','report']},
      page:{type:'integer',minimum:0,maximum:999},id:{type:'string'},revision:{type:'string'},text:{type:'string'}}},
    execute:(_id,args)=>new Promise(resolve=>{
      if (Object.hasOwn(args,'watch')) return resolve({content:[{type:'text',text:'Operation refused'}]})
      const socket=net.connect('/run/manager')
      let reply=''
      socket.setEncoding('utf8')
      socket.on('error',()=>socket.destroy())
      socket.on('data',chunk=>{reply+=chunk})
      socket.on('close',()=>resolve({content:[{type:'text',text:reply || 'Operation unconfirmed. Reconcile with intake before retrying.'}]}))
      socket.write(JSON.stringify(args)+'\n')
    })})
}
