import {createHash,randomUUID} from 'node:crypto'
import fs from 'node:fs'
import net from 'node:net'
import http from 'node:http'
import path from 'node:path'
import {spawn,spawnSync} from 'node:child_process'
import {once} from 'node:events'
import {managerFlags,managerServer} from './manager.mjs'
import {relay} from './routes.mjs'
import {read,leasedToken,workerRelay} from './worker-relay.mjs'

const env = process.env
const dir = env.PI_CODING_AGENT_DIR
const fail = () => { throw new Error('managed session refused') }
// A supervisor owns exactly one Pi session. Until Herdr acknowledges
// its startup report, neither status updates nor name publication are valid.
let sessionPath, pendingSession = false
// Pi 1.6 persists new sessions lazily. Reserve its version-3 header and
// pass one explicit file so the first hook cannot choose its own UUID.
function reserveSession(root) {
  const id = randomUUID()
  const timestamp = new Date().toISOString()
  const folder = dir+'/sessions/--'+root.slice(1).replaceAll('/','-').replaceAll(':','-')+'--'
  const file = folder+'/'+timestamp.replace(/[:.]/g,'-')+'_'+id+'.jsonl'
  fs.mkdirSync(folder,{mode:0o700})
  fs.writeFileSync(file,JSON.stringify({type:'session',version:3,id,timestamp,cwd:root})+'\n',{flag:'wx',mode:0o600})
  fs.writeFileSync(dir+'/session.json',JSON.stringify({file}),{flag:'wx',mode:0o600})
  return file
}

// The transcript remains writable by Pi. Never infer its session from
// the filename alone or follow a replaced parent into a host file.
function verifyHeader(file) {
  const fd = fs.openSync(file,fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW | fs.constants.O_NONBLOCK)
  try {
    const stat = fs.fstatSync(fd)
    if (!stat.isFile() || stat.nlink !== 1 || stat.uid !== process.getuid() ||
        fs.readlinkSync('/proc/self/fd/'+fd) !== file) fail()
    const bytes = Buffer.alloc(65536)
    const length = fs.readSync(fd,bytes)
    const end = bytes.subarray(0,length).indexOf(10)
    if (end < 0) fail()
    const header = JSON.parse(bytes.toString('utf8',0,end))
    if (header.type !== 'session' || header.version !== 3 || header.cwd !== process.cwd() ||
        header.id !== path.basename(file).slice(-42,-6)) fail()
  } finally { fs.closeSync(fd) }
}

function report(client, expected, preserveArgv = false) {
  let data = ''
  client.on('error', () => client.destroy())
  client.setTimeout(3000, () => client.destroy())
  client.on('data', chunk => {
    data += chunk
    if (data.length > 8192) return client.destroy()
    if (!data.includes('\n')) return
    client.pause()
    try {
      const {method, id, params:p} = JSON.parse(data)
      if (!['pane.report_agent','pane.report_agent_session'].includes(method) ||
          p.pane_id !== env.HERDR_PANE_ID || p.agent !== 'pi' || p.source !== 'herdr:pi' ||
          !Number.isSafeInteger(p.seq) || !/^herdr:pi:[a-z0-9:]+$/.test(id)) fail()
      const params = {pane_id: p.pane_id, source: p.source, agent: 'pi', seq:p.seq}
      if (method === 'pane.report_agent') {
        if (!['working','blocked','idle'].includes(p.state)) fail()
        params.state = p.state
      }
      // The native lifecycle gate requires the actual Pi start reason
      // before it anchors a new foreground generation to the session.
      if (p.session_start_source !== undefined) {
        if (method !== 'pane.report_agent_session' || !['startup','resume'].includes(p.session_start_source)) fail()
        params.session_start_source = p.session_start_source
      }
      const file = p.agent_session_path
      if (typeof file !== 'string' || file !== expected ||
          p.agent_session_id !== undefined ||
          !/_[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\.jsonl$/.test(file)) fail()
      verifyHeader(file)
      params.agent_session_path = file
      if (!sessionPath) {
        const resume = process.argv.indexOf('--session')
        if (pendingSession || !params.session_start_source ||
            (resume === -1 && params.session_start_source !== 'startup') ||
            (resume !== -1 && process.argv[resume + 1] !== file)) fail()
        pendingSession = true
        client.once('close',()=>{ pendingSession = false })
      } else if (sessionPath !== file) fail()
      const socket = net.connect(env.HERDR_SOCKET_PATH)
      socket.on('error', () => client.destroy())
      socket.setTimeout(2000, () => socket.destroy())
      socket.write(JSON.stringify({id,method,params}) + '\n')
      let reply = ''
      socket.on('data', part => {
        reply += part
        if (reply.length > 65536) return socket.destroy()
        if (!reply.includes('\n')) return
        socket.destroy()
        try {
          const answer = JSON.parse(reply)
          if (answer.id !== id || !answer.result || answer.error) fail()
          verifyHeader(file)
          if (!sessionPath) {
            // Herdr observes the foreground process name. Node's title
            // setter also overwrites /proc/cmdline, destroying the launch
            // arguments verified by the protected worker issuer.
            if (preserveArgv) {
              fs.writeFileSync('/proc/thread-self/comm','pi')
              if (fs.readFileSync('/proc/self/comm','utf8') !== 'pi\n') fail()
            } else process.title = 'pi'
            sessionPath = file
          }
          client.end(JSON.stringify({id,result:true}) + '\n')
        } catch { client.destroy() }
      })
    } catch { client.destroy() }
  })
}

async function start() {
  const config = read(dir + '/launch.json')
  const {root, role, runtime, gems, project} = config
  const policy = read(config.policy)
  if (createHash('sha256').update(JSON.stringify(policy)).digest('hex') !== config.digest) fail()
  const manager = role === 'lab-overseer' || role === 'project-overseer'
  if (policy.role !== role || (manager ? policy.root : policy.worktree) !== root || process.cwd() !== root ||
      !env.HERDR_PANE_ID || !env.HERDR_SOCKET_PATH || env.HERDR_ENV !== '1') fail()
  if (manager) {
    const key = read(runtime.credentials).zai.key
    if (typeof key !== 'string' || !/^[a-zA-Z0-9._~-]{12,}$/.test(key)) fail()
    const current = await managerServer(dir,config,policy,key,read)
    const ops = http.createServer((req,res)=>{
      try { current(); relay(policy,{model:key,forge:'unused-manager-route'},req,res,undefined,current) }
      catch { res.writeHead(403); res.end() }
    })
    const expected = reserveSession(root)
    const reports = net.createServer(client=>report(client,expected,Boolean(policy.worker_lease)))
    for (const [server,file] of [[ops,'operations'],[reports,'reports']]) {
      server.listen(dir+'/'+file)
      await once(server,'listening')
    }
    return launch(managerFlags(dir,config,env,expected))
  }
  const exposed = [root, policy.git, gems, '/usr', ...runtime.path]
  for (const source of [config.policy, runtime.credentials, dir,...(policy.lease ? [policy.credential] : [])]) {
    const real = fs.realpathSync(source)
    if (exposed.some(base => real === base || real.startsWith(base + '/'))) fail()
  }
  if ([root, policy.git].some(base => fs.realpathSync(base) !== base)) fail()
  if (policy.git === project || project.startsWith(policy.git + '/') || policy.git.startsWith(project + '/') ||
      path.basename(policy.git) !== 'git' || path.basename(path.dirname(policy.git)) !== config.assignment) fail()
  const pointer = root + '/.git'
  const pointerStat = fs.lstatSync(pointer)
  if (!pointerStat.isFile() || pointerStat.nlink !== 1) fail()
  const local = root + '/.ace-local'
  const coworker = local + '/coworker'
  const prepare = coworker + '/prepare'
  if (fs.realpathSync(prepare) !== prepare) fail()
  for (const name of fs.readdirSync(prepare)) {
    const stat = fs.lstatSync(prepare + '/' + name)
    if (!stat.isFile() || stat.nlink !== 1) fail()
  }
  const keys = {model:read(runtime.credentials).zai.key, forge:policy.lease ? leasedToken(policy) : policy.token}
  if (!Object.values(keys).every(k => typeof k === 'string' && /^[a-zA-Z0-9._~-]{12,}$/.test(k))) fail()
  const args = process.argv.slice(2)
  let sessions = dir + '/sessions'
  if (args.includes('--session')) {
    const transcript = args[args.indexOf('--session') + 1]
    if (fs.realpathSync(transcript) !== transcript || !fs.statSync(transcript).isFile()) fail()
    sessions = path.dirname(path.dirname(transcript))
    const previous = path.dirname(sessions)
    if (path.basename(sessions) !== 'sessions' || path.dirname(previous) !== path.dirname(dir) ||
        !path.basename(previous).startsWith('ace-session-') ||
        read(previous+'/session.json').file !== transcript ||
        JSON.stringify(read(previous + '/launch.json')) !== JSON.stringify(config)) fail()
  }
  if (!Number.isSafeInteger(policy.expires_at) || policy.expires_at <= Date.now() / 1000) fail()
  // The checked policy carries the original lease expiry across session recovery.
  // Pi appends both system prompts, preserving the packaged role instructions.
  if (policy.lease) args.push('--append-system-prompt',
    `Worker authorization ends at ${new Date(policy.expires_at * 1000).toISOString()}. Check UTC with date -u as needed. ` +
    'Read focused excerpts and preserve required evidence in assignment records. ' +
    'Reserve time for verification and reporting before expiry. Leave unfinished steps open. Check this assignment for a prior report. ' +
    "Only if unable to finish, use the brief's ace-coworker report command once with --result error --message and a quoted account of the cause, " +
    'verified progress and remaining steps. Never duplicate a report, retry uncertain delivery or claim unverified success.')
  const ops = http.createServer(workerRelay(config,policy,keys))
  if (!args.includes('--session')) args.unshift('--session',reserveSession(root))
  const expected = args[args.indexOf('--session')+1]
  verifyHeader(expected)
  const reports = net.createServer(client => report(client, expected))
  for (const [server, file] of [[ops,'operations'],[reports,'reports']]) {
    server.listen(dir + '/' + file)
    await once(server, 'listening')
  }
  // GemsetProvisioner installs binstubs below <bundle>/ruby/<ABI>/bin.
  // Mount only the two public inputs alongside GEM_HOME, never .bundle/config.
  const bundle = path.dirname(path.dirname(gems))
  const gemfile = bundle + '/Gemfile'
  if (path.basename(path.dirname(gems)) !== 'ruby' || fs.realpathSync(gems) !== gems) fail()
  const inner = {
    HOME:'/tmp/home', TERM:'xterm-256color', LANG:'C.UTF-8', PATH:[gems + '/bin',...runtime.path,'/usr/lib/git-core'].join(':'),
    ACE_TOOLCHAIN:'installed', GEM_HOME:gems, GEM_PATH:gems, PI_CODING_AGENT_DIR:dir,
    HERDR_ENV:'1', HERDR_PANE_ID:env.HERDR_PANE_ID, HERDR_SOCKET_PATH:'/run/reports',
    GIT_TERMINAL_PROMPT:'0', GIT_CONFIG_NOSYSTEM:'1', GIT_EXEC_PATH:'/run/git',
    // Repository-only leases bind approval to the issuer's expected
    // account. The provider verifies it against the returned review.
    ACE_LAB_FORGEJO_ACCOUNT:policy.account, ACE_LAB_FORGEJO_ORIGIN:policy.origin,
    ACE_FORGEJO_RELAY:policy.origin, XDG_DATA_HOME:'/tmp/home/data'
  }
  if (role === 'worker' && policy.fork) {
    if (policy.fork === policy.repo || policy.fork.split('/')[0] !== policy.account) fail()
    inner.ACE_LAB_FORGEJO_FORK = policy.origin + '/' + policy.fork
  }
  const flags = ['--unshare-all','--die-with-parent','--new-session','--cap-drop','ALL','--clearenv',
    '--proc','/proc','--dev','/dev','--tmpfs','/tmp','--dir',inner.HOME]
  for (const [key,value] of Object.entries(inner)) flags.push('--setenv',key,value)
  for (const entry of ['/usr/bin','/usr/lib','/usr/share','/bin','/lib','/lib64','/usr/lib64',
      '/usr/local/lib/node_modules/@earendil-works/pi-coding-agent',gems,...new Set(runtime.path.filter(p => !p.startsWith('/usr/') && p !== '/bin'))]) {
    if (!fs.existsSync(entry) || entry === '/usr/local/bin') continue
    if (fs.lstatSync(entry).isSymbolicLink()) flags.push('--symlink',fs.readlinkSync(entry),entry)
    else flags.push('--ro-bind',entry,entry)
  }
  for (const file of [gemfile,gemfile+'.lock']) {
    const stat = fs.lstatSync(file)
    if (!stat.isFile() || stat.nlink !== 1 || fs.realpathSync(file) !== file) fail()
    flags.push('--ro-bind',file,file)
  }
  // Bundler binstubs select their own Gemfile. Freeze that bundle alone.
  flags.push('--ro-bind',import.meta.dirname+'/installed-bundle.yml',bundle+'/.bundle/config')
  const tools = path.dirname(runtime.path[0]) + '/tools/fj'
  if (fs.existsSync(tools)) flags.push('--ro-bind',tools,tools)
  for (let i=0;i<args.length;i++) if (args[i] === '--extension') {
    const ext = args[++i]
    if (!ext.startsWith(path.dirname(runtime.path[0]) + '/pi-extensions/') || fs.realpathSync(ext) !== ext) fail()
    flags.push('--ro-bind',path.dirname(ext),path.dirname(ext))
  }
  flags.push('--bind', root, root, '--ro-bind',pointer,pointer,'--bind', policy.git, project + '/.git',
    // Pin every ancestor as a distinct mount point. Neither rename nor
    // exchange can replace any component of the host commission path.
    '--bind',local,local,'--bind',coworker,coworker,'--ro-bind',prepare,prepare,
    '--ro-bind',dir + '/public','/run/pi','--tmpfs',dir,'--bind',sessions,sessions,
    '--ro-bind',dir + '/reports','/run/reports','--ro-bind',dir + '/operations','/run/operations',
    '--ro-bind',import.meta.dirname + '/git-remote-https','/run/git/git-remote-https',
    '--ro-bind',import.meta.dirname + '/inside.mjs','/run/inside.mjs',
    '--chdir',root,'--',runtime.node,'/run/inside.mjs',runtime.pi,...args)
  if (!policy.lease) return launch(flags)
  // The host descriptor never enters Pi. Bubblewrap keeps its lock
  // until the sandbox exits, including after a lost Herdr receipt.
  const file = path.dirname(config.policy)+'/worker.lock'
  const fd = fs.openSync(file,fs.constants.O_RDONLY|fs.constants.O_NOFOLLOW|fs.constants.O_NONBLOCK)
  try {
    const stat = fs.fstatSync(fd,{bigint:true})
    if (!stat.isFile() || stat.nlink !== 1n || policy.lifetime !== stat.dev+':'+stat.ino ||
        spawnSync('/usr/bin/flock',['-xn','3'],{stdio:['ignore','ignore','ignore',fd],env:{}}).status !== 0 ||
        createHash('sha256').update(JSON.stringify(read(config.policy))).digest('hex') !== config.digest ||
        leasedToken(policy) !== keys.forge || policy.expires_at <= Date.now()/1000) fail()
    launch(['--sync-fd','3',...flags],['inherit','inherit','inherit',fd])
  } finally { fs.closeSync(fd) }
}

function launch(flags,stdio='inherit') {
  const child = spawn('/usr/bin/bwrap',flags,{stdio,env:{}})
  child.once('error', () => process.exit(1))
  child.once('exit', code => process.exit(code ?? 1))
}

process.on('uncaughtException', () => process.exit(1))
start().catch(() => { console.error('Managed session isolation unavailable'); process.exit(1) })
