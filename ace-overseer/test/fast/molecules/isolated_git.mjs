// Run only inside a disposable, offline network namespace. The HTTP client
// and git-http-backend are real. No upstream network transport is created.
import {relay} from '/run/routes.mjs'
import {execFile,execFileSync} from 'node:child_process'
import {promisify} from 'node:util'
import {PassThrough} from 'node:stream'
import {EventEmitter,once} from 'node:events'
import http from 'node:http'
import assert from 'node:assert/strict'
import fs from 'node:fs'

const policy = {origin:'https://forge.invalid', repo:'owner/project', fork:'builder/project',
  account:'builder', role:'worker', expires_at:Math.floor(Date.now()/1000)+60}
const keys = {model:'synthetic-model-key', forge:'synthetic-forge-key'}
const env = {PATH:'/usr/bin:/usr/lib/git-core', HOME:'/tmp', GIT_EXEC_PATH:'/run/git', GIT_CONFIG_NOSYSTEM:'1',
  GIT_TERMINAL_PROMPT:'0', ACE_FORGEJO_RELAY:policy.origin}
const backend = '/usr/lib/git-core/git-http-backend'
const git = async (...args) => (await promisify(execFile)('/usr/bin/git',args,{env})).stdout.trim()
const transport = (url, {method,headers}, reply) => {
  const target = new URL(url)
  assert.equal(target.origin,policy.origin)
  assert.equal(headers.Authorization,'Basic '+Buffer.from('builder:'+keys.forge).toString('base64'))
  const upstream = new EventEmitter()
  upstream.setTimeout = () => {}
  upstream.end = payload => {
    const raw = execFileSync(backend,[],{input:payload, env:{
      PATH:'/usr/bin', GIT_PROJECT_ROOT:'/tmp/server', GIT_HTTP_EXPORT_ALL:'1', REMOTE_USER:policy.account,
      REQUEST_METHOD:method, PATH_INFO:target.pathname, QUERY_STRING:target.search.slice(1),
      CONTENT_TYPE:headers['Content-Type'], CONTENT_LENGTH:String(payload.length)
    }})
    const split = raw.indexOf('\r\n\r\n')
    assert.ok(split>0)
    const result = new PassThrough()
    result.headers = {}
    result.statusCode = Number(/^Status: (\d+)/mi.exec(raw.subarray(0,split).toString())?.[1] ?? 200)
    reply(result)
    result.end(raw.subarray(split+4))
  }
  return upstream
}
const server = http.createServer((req,res) => relay(policy,keys,req,res,transport))
server.listen(19081,'127.0.0.1')
await once(server,'listening')
try {
  const paths = ['/tmp/server/owner/project.git','/tmp/server/builder/project.git']
  for (const repo of paths) await git('init','--bare','-b','main',repo)
  await git('init','-b','main','/tmp/source')
  fs.writeFileSync('/tmp/source/test','synthetic\n')
  await git('-C','/tmp/source','add','test')
  await git('-C','/tmp/source','-c','user.name=fixture','-c','user.email=test@example.invalid','commit','-m','synthetic')
  const head = await git('-C','/tmp/source','rev-parse','HEAD')
  await git('-C','/tmp/source','push',paths[0],'main')
  await git('init','/tmp/client')
  const client = (...args) => git('-C','/tmp/client',...args)
  await client('remote','add','origin',policy.origin+'/'+policy.repo+'.git')
  assert.equal(await client('remote','get-url','origin'),policy.origin+'/'+policy.repo+'.git')
  await client('fetch','origin','main')
  assert.equal(await client('rev-parse','FETCH_HEAD'),head)
  const fork = policy.origin+'/'+policy.fork+'.git'
  await client('push',fork,'FETCH_HEAD:refs/heads/candidate')
  assert.equal(await git('--git-dir='+paths[1],'rev-parse','refs/heads/candidate'),head)
  await assert.rejects(client('push','origin','FETCH_HEAD:refs/heads/forbidden'),/403/)
  policy.role = 'verifier'
  await assert.rejects(client('push',fork,'FETCH_HEAD:refs/heads/forbidden'),/403/)
  assert.equal(await git('--git-dir='+paths[0],'branch','--format=%(refname:short)'),'main')
  assert.equal(await git('--git-dir='+paths[1],'branch','--format=%(refname:short)'),'candidate')
} finally { server.close() }
