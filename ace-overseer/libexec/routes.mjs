// No caller-supplied host, headers, token, redirect or command line is
// forwarded. Only this process, outside the namespaces, sees live keys.
import https from 'node:https'

export function route(policy, method, path, body) {
  if (!Number.isSafeInteger(policy.expires_at) || policy.expires_at <= Date.now() / 1000) return
  const {origin, repo, fork, account, role, number, head} = policy
  const json = () => JSON.parse(body)
  if (method === 'POST' && path === '/v4/chat/completions' && json().model === 'glm-5.4' && json().stream === true) {
    return {origin: policy.provider, path, kind: 'model'}
  }
  if (role === 'lab-overseer' || role === 'project-overseer') return
  for (const project of [repo, fork].filter(Boolean)) {
    for (const service of ['git-upload-pack', 'git-receive-pack']) {
      if (service === 'git-receive-pack' && (role !== 'worker' || project !== fork || fork === repo || fork.split('/')[0] !== account)) continue
      const base = '/' + project + '.git/'
      if ((method === 'GET' && path === base + 'info/refs?service=' + service) ||
          (method === 'POST' && path === base + service)) {
        return {origin, path, kind: 'git', service}
      }
    }
  }
  const api = {origin, path, kind: 'forge'}
  if (method === 'GET' && path === '/api/v1/version') return api
  const prefix = '/api/v1/repos/' + repo
  if (!path.startsWith(prefix)) return
  const suffix = path.slice(prefix.length)
  if (method === 'GET') {
    // Match the exact query shapes emitted by Faraday and HttpClient.
    // Unknown, repeated or encoded parameters must never reach the forge.
    const [resource, query = '', ...extra] = suffix.split('?')
    if (extra.length || suffix.endsWith('?')) return
    if (/[^a-z0-9=&]/.test(query)) return
    const params = new URLSearchParams(query)
    if (params.size !== new Set(params.keys()).size || params.toString() !== query) return
    if (params.has('state')) {
      if (resource !== '/pulls' || params.get('state') !== 'open') return
      params.delete('state')
    }
    const page = params.size === 2 && params.get('limit') === '50' && /^[1-9]\d*$/.test(params.get('page'))
    if (params.size && !page) return
    if (resource === '/forks') return role === 'worker' && page ? api : undefined
    if (/^(?:\/(?:pulls(?:\/[1-9]\d*(?:\/(?:files|reviews(?:\/[1-9]\d*(?:\/comments)?)?))?)?|issues\/[1-9]\d*(?:\/comments)?|commits\/[a-f0-9]{40}\/status))?$/.test(resource)) return api
  }
  if (method !== 'POST') return
  const form = json()
  const only = (...keys) => Object.entries(form).every(([key,value]) => keys.includes(key) && typeof value === 'string')
  if (role === 'worker' && suffix === '/pulls' && fork && fork !== repo && fork.split('/')[0] === account &&
      only('head','base','title','body') && form.title?.trim() && !/^(?:WIP:|\[WIP\])/i.test(form.title.trim()) &&
      form.head === account + ':' + policy.branch && form.base === policy.base) return api
  if (!Number.isSafeInteger(number) || number < 1 || !/^[0-9a-f]{40}$/.test(head)) return
  if (role === 'verifier') {
    if (suffix === '/issues/' + number + '/comments' && only('body')) return api
    if (suffix === '/pulls/' + number + '/reviews' && only('body','commit_id','event') &&
        form.commit_id === head && ['APPROVED','REQUEST_CHANGES','COMMENT'].includes(form.event)) return api
  }
  if (role === 'integrator' && suffix === '/pulls/' + number + '/merge' && only('Do','head_commit_id') &&
      form.head_commit_id === head && ['merge','squash','rebase'].includes(form.Do) && form.Do === policy.method) return api
}

// Check decoded JSON strings as well as raw bytes. Provider SSE deltas
// can split a single string over many events.
function sensitive(content, kind, secrets) {
  const match = data => secrets.some(secret => data.includes(secret))
  if (match(content)) return true
  if (kind === 'git') return false
  if (!content.length) return kind === 'model'
  const values = new Map()
  function visit(value, field) {
    if (typeof value === 'string') {
      if (!values.has(field)) values.set(field, [])
      values.get(field).push(value)
    } else if (value && typeof value === 'object') {
      for (const [key, nested] of Object.entries(value)) {
        if (match(key)) throw new Error()
        visit(nested, key)
      }
    }
  }
  try {
    if (kind === 'model') {
      const stream = new TextDecoder('utf-8', {fatal:true}).decode(content).replaceAll('\r\n','\n')
      const frames = stream.trimEnd().split(/\n\n+/)
      if (frames.length < 2 || !/^data: ?\[DONE\]$/.test(frames.pop())) return true
      for (const frame of frames) {
        if (!/^data: ?[^\r\n]+$/.test(frame)) return true
        const data = JSON.parse(frame.slice(5))
        if (!Array.isArray(data?.choices)) return true
        visit(data, '')
      }
    } else visit(JSON.parse(content), '')
  } catch { return true }
  return [...values.values()].some(parts => match(parts.join('')))
}

export function relay(policy, keys, request, response, transport = https.request, current) {
  const deny = () => { if (!response.headersSent) response.writeHead(403); response.end() }
  const buffers = []
  let size = 0
  request.on('error', deny)
  request.on('data', chunk => {
    size += chunk.length
    if (size <= 64 * 1024 * 1024) buffers.push(chunk)
  })
  request.on('end', () => {
    if (size > 64 * 1024 * 1024) return deny()
    try {
      const body = Buffer.concat(buffers)
      const method = request.method
      const target = route(policy, method, request.url, body)
      if (!target || (method === 'GET' && size)) return deny()
      const basic = Buffer.from(policy.account + ':' + keys.forge).toString('base64')
      // Canonicalize JSON before forwarding to avoid parser differentials.
      const payload = target.kind !== 'git' && size ? Buffer.from(JSON.stringify(JSON.parse(body))) : body
      const headers = {
        Authorization: target.kind === 'model' ? 'Bearer ' + keys.model :
          target.kind === 'git' ? 'Basic ' + basic : 'token ' + keys.forge,
        'Content-Type': target.kind === 'git' ? 'application/x-' + target.service + '-request' : 'application/json',
        'Content-Length': payload.length
      }
      // Never spend authorization sampled before a slow upload.
      current?.()
      if (policy.expires_at <= Date.now()/1000) return deny()
      const upstream = transport(target.origin + target.path, {method, headers, agent: false}, result => {
        if (result.statusCode < 200 || result.statusCode >= 300 || result.headers['content-encoding']) {
          result.resume()
          const status = result.statusCode
          response.writeHead(status >= 400 && status < 600 ? status : 403)
          return response.end()
        }
        if (target.kind === 'model' &&
            result.headers['content-type']?.split(';')[0].trim().toLowerCase() !== 'text/event-stream') {
          result.resume()
          return deny()
        }
        // Buffer the complete response, including SSE, before releasing any
        // bytes. A match across two network chunks must also fail closed.
        let bytes = 0
        const parts = []
        result.on('error', deny)
        result.on('data', part => {
          bytes += part.length
          if (bytes > 64 * 1024 * 1024) return result.destroy(new Error())
          parts.push(part)
        })
        result.on('end', () => {
          const content = Buffer.concat(parts)
          if (sensitive(content, target.kind, [keys.model, keys.forge, basic])) return deny()
          const type = target.kind === 'model' ? 'text/event-stream' :
            target.kind === 'git' ? 'application/x-' + target.service + (method === 'GET' ? '-advertisement' : '-result') : 'application/json'
          response.writeHead(result.statusCode, {'Content-Type': type})
          response.end(content)
        })
      })
      upstream.on('error', deny)
      upstream.setTimeout(300000, () => upstream.destroy())
      upstream.end(payload)
    } catch { deny() }
  })
}
