// Runs inside the private network namespace. The listener is visible only
// to this executor. The parent authenticates each permitted operation.
import fs from 'node:fs'
import net from 'node:net'
import {spawn} from 'node:child_process'
// Pi writes lockfiles and caches beside its dummy credentials.
for (const name of ['models.json','auth.json','settings.json']) {
  fs.copyFileSync('/run/pi/' + name, process.env.PI_CODING_AGENT_DIR + '/' + name)
}
// The installed CLI checks its account list before invoking the API.
// This entry has no authority. The outer relay never consumes its token.
if (process.env.ACE_FORGEJO_RELAY) {
  const data = process.env.XDG_DATA_HOME + '/forgejo-cli'
  fs.mkdirSync(data, {recursive:true, mode:0o700})
  fs.writeFileSync(data + '/keys.json', JSON.stringify({
    hosts:{[new URL(process.env.ACE_FORGEJO_RELAY).host]:{type:'Application',token:'isolated'}}, aliases:{}, default_ssh:[]
  }), {mode:0o600})
}
const gateway = net.createServer(client => {
  const broker = net.connect('/run/operations')
  client.on('error', () => broker.destroy())
  broker.on('error', () => client.destroy())
  client.pipe(broker).pipe(client)
})
gateway.listen(19081, '127.0.0.1', () => {
  const [pi, ...args] = process.argv.slice(2)
  const child = spawn(process.execPath, [pi, ...args], {stdio: 'inherit'})
  child.once('exit', code => process.exit(code ?? 1))
})
