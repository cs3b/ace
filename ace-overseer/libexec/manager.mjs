import fs from 'node:fs'
import net from 'node:net'
import path from 'node:path'
import {createHash} from 'node:crypto'
import {once} from 'node:events'
import {spawn,spawnSync} from 'node:child_process'
import {createInterface} from 'node:readline'

const refuse = () => { throw new Error('manager request refused') }
const hash = value => createHash('sha256').update(value).digest('hex')
const id = value => typeof value === 'string' && /^[a-zA-Z0-9][a-zA-Z0-9:._-]{0,255}$/.test(value)
// Eyes also names PRs as forge#number and suffixes collisions with #2, #3, ...
// Keep the total id bound and forward the exact status filter.
const eyesRef = value => id(value) || (typeof value === 'string' && value.length <= 256 &&
  /^[a-zA-Z0-9][a-zA-Z0-9:._-]*#[1-9]\d*(?:#(?:[2-9]|[1-9]\d+))?$/.test(value))
const same = (left,right) => JSON.stringify(left) === JSON.stringify(right)

// Only the packaged Wake adapter receives this interface. The attached
// runner and the existing actor store stay in the host PID namespace.
export function wakeCommand(argv, actor, eyes, session) {
  if (!Array.isArray(argv) || !argv.every(arg=>typeof arg==='string') ||
      !same(argv.slice(0,3),['--actor',actor,'--target']) || argv[4] !== '--json' ||
      !/^pi:[a-f0-9-]{36}$/.test(argv[3]) || (session && argv[3] !== session)) refuse()
  const prefix = argv.slice(0,5)
  const args = argv.slice(5)
  if (args[0] === '--present') prefix.push(args.shift())
  const [kind,action,value] = args
  if (same(args,['state','import'])) return {argv:[...prefix,...args],input:'{}'}
  if (same(args,['run','--attached'])) return {argv:[...prefix,...args],attached:true}
  if (!prefix.includes('--present') && same(args,['eyes','start','--config',eyes])) return {argv:[...prefix,...args]}
  if (kind === 'delivery') {
    if (args.length === 4 && ['ready','busy'].includes(action) && value === '--pid' && /^[1-9]\d*$/.test(args[3])) {
      return {argv:[...prefix,'delivery',action,'--pid',String(process.pid)]}
    }
    if (args.length === 2 && ['ready','active','busy','settle','settle-busy','suspend','uncertain'].includes(action)) return {argv:[...prefix,...args]}
    if (['settle','settle-busy','receipt'].includes(action) && args.length > 2 && args.length <= 34 && !prefix.includes('--present') &&
        args.slice(2).every(receipt => /^[0-9a-f]{64}$/.test(receipt))) return {argv:[...prefix,...args]}
    if (args.length === 3 && ['confirm','reject'].includes(action) && id(value)) return {argv:[...prefix,...args]}
    if (args.length === 4 && action === 'quota' && value === '--message') {
      return {argv:[...prefix,'delivery','quota','--message','provider request failed']}
    }
  }
  // A manager commission never grants arbitrary queue acknowledgment.
  // Readiness and a presented revision cannot substitute for owner approval.
  if (kind === 'eyes' && ((args.length === 2 && ['status','observe','process-reports'].includes(action)) ||
      (args.length === 3 && action === 'status' && eyesRef(value)))) {
    return {argv:[...prefix,...args],effect:action === 'process-reports'}
  }
  refuse()
}

export function operation(request) {
  const {action,id:ref,revision,text} = request
  const exact = names => same(Object.keys(request).sort(), names.sort())
  if (action === 'intake' && (exact(['action']) || (exact(['action','id']) && id(ref)) ||
      (exact(['action','page']) && Number.isInteger(request.page) && request.page >= 0 && request.page < 1000))) return
  if (['read','delegate','handoff'].includes(action) && exact(['action','id','revision']) &&
      id(ref) && typeof revision === 'string' && /^[a-f0-9]{64}$/.test(revision)) return
  if (['question','report'].includes(action) && exact(['action','text']) &&
      typeof text === 'string' && text.trim() && Buffer.byteLength(text) <= 2000 && !/[\x00-\x1f]/.test(text)) return
  refuse()
}

function projection(row, watch) {
  if (!watch) return row
  if (row.schema !== 'ace.watch.result/v1') refuse()
  const events = (row.events ?? []).map(({id,kind,text,receipts}) => {
    if (receipts === undefined) return {id,kind,text}
    if (kind !== 'eyes' || !Array.isArray(receipts) || receipts.length > 20 ||
        !receipts.every(value => typeof value === 'string' && /^[0-9a-f]{64}$/.test(value))) refuse()
    return {id,kind,text,receipts}
  })
  const sources = Object.fromEntries(Object.entries(row.sources ?? {}).map(([key,value])=>[key,{status:value.status}]))
  return {schema:row.schema,binding:row.binding,state_path:row.state_path,text:row.text,
    events,sources,processing:row.processing,summary:row.summary}
}

export async function managerServer(dir, config, policy, key, read) {
  const {root, gems, runtime, eyes} = config
  let target
  const host = {PATH:[gems+'/bin', ...runtime.path].join(':'),GEM_HOME:gems,GEM_PATH:gems,ACE_TOOLCHAIN:'installed',ACE_EYES_REPORTS_ONLY:'1',
    GIT_TERMINAL_PROMPT:'0',GIT_CONFIG_NOSYSTEM:'1',GIT_CONFIG_GLOBAL:'/dev/null',
    GIT_CONFIG_COUNT:'1',GIT_CONFIG_KEY_0:'core.hooksPath',GIT_CONFIG_VALUE_0:'/dev/null',
    HOME:policy.home, LANG:'C.UTF-8', TMPDIR:path.dirname(dir), HERDR_ENV:'1',
    HERDR_PANE_ID:process.env.HERDR_PANE_ID, HERDR_WORKSPACE_ID:process.env.HERDR_WORKSPACE_ID,
    HERDR_SOCKET_PATH:runtime.herdr.socket, ACE_MANAGER_POLICY:config.policy, ACE_MANAGER_DIGEST:config.digest}
  const current = () => {
    if (hash(JSON.stringify(read(config.policy))) !== config.digest ||
        hash(fs.readFileSync(eyes)) !== config.eyesDigest || policy.expires_at <= Date.now()/1000) refuse()
  }
  current()
  const server = net.createServer(socket => {
    socket.setTimeout(135000,()=>socket.destroy())
    socket.on('error',()=>socket.destroy())
    let data = ''
    socket.setEncoding('utf8')
    socket.on('data',chunk=>{
      data += chunk
      if (data.length>8192) return socket.destroy()
      if (!data.includes('\n')) return
      socket.removeAllListeners('data')
      try {
        current()
        const request = JSON.parse(data)
        const watch = Object.hasOwn(request,'watch')
        let command
        if (watch) {
          command = wakeCommand(request.watch,policy.recipient,eyes,target)
          // Keep the first prompt and readiness handshake independent of
          // automatic delivery. Only the supervisor can supply this flag.
          if (policy.hold === true) command.argv.push('--defer-delivery')
          // Report processing never acquires wakes. The protected
          // report launcher requires the exact validated argument list.
          else if (policy.hold === false && policy.worker_lease && !command.effect) command.argv.push('--changes-only')
          target ??= command.argv[3]
          command.file = gems+'/bin/ace-watch'
        } else {
          operation(request)
          if (JSON.stringify(request).includes(key)) refuse()
          command = {file:'/usr/bin/ruby',argv:[import.meta.dirname+'/manager-operation.rb'],input:data,
            effect:['delegate','handoff'].includes(request.action)}
        }
        if (command.effect && policy.hold !== false) refuse()
        if (watch && command.effect) {
          const check = spawnSync('/usr/bin/ruby',[import.meta.dirname+'/manager-operation.rb'],{
            cwd:root,env:host,input:'{"action":"ready"}',timeout:15000})
          if (check.status !== 0 || check.stdout.toString() !== 'true') refuse()
          current()
        }
        const child = spawn(command.file,command.argv,{cwd:root,env:host,stdio:['pipe','pipe','ignore']})
        socket.once('close',()=>{child.stdin.end(); if (child.exitCode === null) child.kill()})
        child.stdin.on('error',()=>socket.destroy())
        child.on('error',()=>socket.destroy())
        if (!command.attached) child.stdin.end(command.input)
        else socket.setTimeout(0)
        let result
        const lines = createInterface({input:child.stdout})
        lines.on('line',line=>{
          try {
            current()
            if (line.length>16*1024*1024 || result) refuse()
            const frame = JSON.stringify(projection(JSON.parse(line),watch))
            if (frame.includes(key) || frame.length>1024*1024) refuse()
            if (command.attached) socket.write(frame+'\n')
            else result = frame
          } catch { socket.destroy() }
        })
        child.on('close',code=>{
          if (!command.attached && code===0 && result) socket.end(result+'\n')
          else socket.destroy()
        })
      } catch { socket.destroy() }
    })
  })
  server.listen(dir+'/manager')
  await once(server,'listening')
  return current
}

// No project mount, system shell, installed CLI directory or generic Herdr
// control socket. Ignore caller-supplied tool, extension and prompt flags.
export function managerFlags(dir, config, env, expected) {
  const {root,role,runtime,eyes} = config
  const sdk = path.dirname(path.dirname(path.dirname(path.dirname(runtime.pi))))
  if (runtime.pi !== sdk+'/@earendil-works/pi-coding-agent/dist/cli.js' || path.basename(sdk) !== 'node_modules') refuse()
  const extensions = path.dirname(runtime.path[0])+'/pi-extensions'
  const wake = extensions+'/ace-wake'
  const herdr = extensions+'/herdr-agent-state.ts'
  const inner = {HOME:'/tmp/home',PATH:'/usr/bin',TERM:'xterm-256color',LANG:'C.UTF-8',
    PI_CODING_AGENT_DIR:dir, PI_SKIP_VERSION_CHECK:'1', ACE_TOOLCHAIN:'installed',ACE_EYES_REPORTS_ONLY:'1',
    HERDR_ENV:'1',HERDR_PANE_ID:env.HERDR_PANE_ID,HERDR_SOCKET_PATH:'/run/reports',
    ACE_OVERSEER_FIRST_PROMPT:config.prompt,ACE_OVERSEER_EYES_CONFIG:eyes,ACE_WATCH_EXECUTABLE:'/run/watch-proxy'}
  const flags=['--unshare-all','--die-with-parent','--new-session','--cap-drop','ALL','--clearenv',
    '--proc','/proc','--dev','/dev','--tmpfs','/tmp','--dir',inner.HOME,'--dir',root]
  for (const [k,v] of Object.entries(inner)) flags.push('--setenv',k,v)
  for (const file of ['/usr/bin/node','/usr/lib','/usr/lib64','/lib','/lib64']) {
    if (!fs.existsSync(file)) continue
    if (fs.lstatSync(file).isSymbolicLink()) flags.push('--symlink',fs.readlinkSync(file),file)
    else flags.push('--ro-bind',file,file)
  }
  for (const source of [config.policy,runtime.credentials,runtime.herdr.socket,dir]) {
    const absolute = fs.realpathSync(source)
    if (['/usr/lib','/usr/lib64',sdk,wake,herdr].some(mount=>absolute===mount || absolute.startsWith(mount+'/'))) refuse()
  }
  for (const file of [sdk,wake,herdr]) {
    if (fs.realpathSync(file) !== file) refuse()
    flags.push('--ro-bind',file,file)
  }
  const args = ['--session',expected,'--model','zai/glm-5.4','--thinking','medium','--no-context-files','--no-skills',
    '--no-prompt-templates','--no-themes','--no-extensions','--extension',wake+'/index.js','--extension',herdr,
    '--extension','/run/manager-tools.mjs','--tools','ace_eyes,ace_manage',
    '--append-system-prompt','/run/manager.md']
  if (process.argv.includes(config.prompt)) args.push(config.prompt)
  for (const name of ['watch-proxy','manager-tools.mjs','inside.mjs','manager.md']) {
    flags.push('--ro-bind',import.meta.dirname+'/'+name,'/run/'+name)
  }
  for (const name of ['manager','reports','operations']) flags.push('--ro-bind',dir+'/'+name,'/run/'+name)
  return [...flags,'--ro-bind',dir+'/public','/run/pi','--ro-bind',dir+'/public/eyes.json',eyes,
    '--tmpfs',dir,'--bind',dir+'/sessions',dir+'/sessions','--chdir',root,
    '--',runtime.node,'/run/inside.mjs',runtime.pi,...args]
}
