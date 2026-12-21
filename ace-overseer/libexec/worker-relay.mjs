import {createHash} from 'node:crypto'
import fs from 'node:fs'
import {relay} from './routes.mjs'

const fail = () => { throw new Error('managed session refused') }
export function read(file) {
  const fd = fs.openSync(file, fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW | fs.constants.O_NONBLOCK)
  try {
    const stat = fs.fstatSync(fd)
    if (!stat.isFile() || stat.size > 65536 || (stat.mode & 0o777) !== 0o600 ||
        ![0, process.getuid()].includes(stat.uid)) fail()
    return JSON.parse(fs.readFileSync(fd))
  } finally { fs.closeSync(fd) }
}

export function leasedToken(policy) {
  if (policy.state !== 'active' || policy.role !== 'worker' || !['worker','bootstrap-worker'].includes(policy.commission) ||
      fs.realpathSync(policy.credential) !== policy.credential) fail()
  const fd = fs.openSync(policy.credential,fs.constants.O_RDONLY|fs.constants.O_NOFOLLOW|fs.constants.O_NONBLOCK)
  try {
    const stat = fs.fstatSync(fd)
    if (!stat.isFile() || stat.nlink !== 1 || stat.uid !== process.getuid() ||
        stat.size > 4096 || (stat.mode & 0o777) !== 0o400) fail()
    return fs.readFileSync(fd,'utf8')
  } finally { fs.closeSync(fd) }
}

export function workerRelay(config, policy, keys, transport) {
  const current = () => {
    if (policy.lease && (createHash('sha256').update(JSON.stringify(read(config.policy))).digest('hex') !== config.digest ||
        leasedToken(policy) !== keys.forge)) fail()
  }
  return (req,res) => {
    try {
      current()
      relay(policy, keys, req, res, transport, current)
    } catch { res.writeHead(403); res.end() }
  }
}
