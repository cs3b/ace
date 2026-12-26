import net from 'node:net'

const taskLookup = 'For an overseer-task wake, call {"action":"intake","id":"<manager id from Eyes>"} afresh. Omit page and revision. Never scan history for that id.'

const reportLookup = 'For a report wake marked for intake, use intake with that exact HITL id, then call read_request from the matching unrestricted event before judgment. Preserve holds.'

// Feedback only. The privileged server independently validates every request.
function correction(args) {
  const unknown = 'Choose intake, read, delegate, handoff, question or report.'
  if (!args || typeof args !== 'object' || Array.isArray(args)) return unknown
  const {action,id,revision,page,text} = args
  const exact = (...fields) => Object.hasOwn(args,'action') &&
    Object.keys(args).length === fields.length+1 && fields.every(field=>Object.hasOwn(args,field))
  const validId = typeof id === 'string' && /^[a-zA-Z0-9][a-zA-Z0-9:._-]{0,255}$/.test(id)
  if (action === 'intake') {
    if (exact() || (exact('id') && validId) ||
        (exact('page') && Number.isInteger(page) && page >= 0 && page < 1000)) return
    return taskLookup+' For history use only action and integer page (0–999).'
  }
  if (['read','delegate','handoff'].includes(action)) {
    if (exact('id','revision') && validId && typeof revision === 'string' && /^[a-f0-9]{64}$/.test(revision)) return
    return 'Use only {"action":"'+action+'","id":"<id>","revision":"<64 lowercase hex from fresh intake>"}. Omit text and page. '+
      (action === 'read' ? 'Read is HITL only. '+taskLookup : 'Use the eligible manager row.')
  }
  if (action === 'question' || action === 'report') {
    if (exact('text') && typeof text === 'string' && text.trim() && Buffer.byteLength(text) <= 2000 &&
        !/\p{Cc}/u.test(text)) return
    return 'Use only {"action":"'+action+'","text":"<one line>"}. Omit id, revision and page. Use nonblank text without control characters, at most 2000 UTF-8 bytes.'
  }
  return unknown
}

function refusal(args) {
  const hint = correction(args)
  if (hint) return 'Operation refused locally, not sent. '+hint
}

// managerServer sends exactly one JSON object followed by LF on success.
// Never present a fragment as a receipt for a potentially completed effect.
function completeReply(chunks) {
  try {
    const frame = new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(Buffer.concat(chunks))
    if (!frame.endsWith('\n') || frame.indexOf('\n') !== frame.length-1) return
    const row = JSON.parse(frame)
    if (row && typeof row === 'object' && !Array.isArray(row) && Object.keys(row).length) return frame
  } catch {
    // Invalid UTF-8 or JSON leaves delivery uncertain.
  }
}

export default function install(pi) {
  const tools = ['ace_eyes','ace_manage']
  pi.on('session_start',()=>pi.setActiveTools(tools))
  pi.on('tool_call',event=>{
    if (!tools.includes(event.toolName)) return {block:true,reason:'Manager tool denied'}
  })
  pi.on('user_bash',()=>({result:{output:'Manager shell denied',exitCode:1,cancelled:false,truncated:false}}))
  pi.registerTool({name:'ace_manage',label:'Coordinate',
    description:taskLookup+' '+reportLookup+' Read (HITL only), delegate and handoff require only action, id and revision. Question and report require only action and text.',
    parameters:{type:'object',additionalProperties:false,required:['action'],properties:{
      action:{type:'string',enum:['intake','read','delegate','handoff','question','report']},
      page:{type:'integer',minimum:0,maximum:999,description:'Optional zero-based intake history page, only without id. The first page is 0.'},
      id:{type:'string',description:'For targeted intake use the exact overseer-task or HITL event id from Eyes. Read takes a HITL event id.'},
      revision:{type:'string',description:'Copy from fresh intake for read, delegate or handoff only.'},
      text:{type:'string',description:'Only for question and report. One nonblank line, at most 2000 UTF-8 bytes. Omit id, revision and page.'}}},
    // Pi can coerce values during schema validation. Check the original
    // arguments first, and keep the same guard for direct tool invocations.
    prepareArguments(args) {
      const error = refusal(args)
      if (error) throw new Error(error)
      return args
    },
    execute:(_id,args)=>new Promise(resolve=>{
      const error = refusal(args)
      if (error) return resolve({content:[{type:'text',text:error}]})
      const socket=net.connect('/run/manager')
      const chunks = []
      socket.on('error',()=>socket.destroy())
      socket.on('data',chunk=>chunks.push(chunk))
      const unconfirmed = args.action === 'read'
        ? 'Read unconfirmed. Only HITL events support read. '+taskLookup
        : ['question','report'].includes(args.action)
          ? 'Delivery unconfirmed. Do not retry without checking the delivery receipt.'
          : 'Operation unconfirmed. Reconcile with targeted intake before any retry.'
      socket.on('close',hadError=>{
        const reply = !hadError && socket.readableEnded && completeReply(chunks)
        resolve({content:[{type:'text',text:reply || unconfirmed}]})
      })
      socket.write(JSON.stringify(args)+'\n')
    })})
}
