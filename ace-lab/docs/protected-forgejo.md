# Protected Forgejo worker issuer

The operator installs this Linux-only capability separately from ordinary
Auth. Keep worker delegation disabled until acceptance passes. The host
must be available to delete tokens. Forgejo has no native TTL here.
A network outage or suspended host can extend remote validity. If that
risk is unacceptable, keep the profile disabled.

## Authority

Use the [worker handoff](../../ace-overseer/docs/worker-handoff.md) with
a dedicated profile, explicit private credentials_dir, and the default issuer
`issuer: {mode: forgejo-owner-v1, account: builder, url: https://forge.example}`.
For socket activation add only the transport field described below.
Only the installed host launcher calls this profile. Deny project and
model access to launcher code, host sockets, the real /proc, the handoff
directory, and the sudo command. No unconfined untrusted processes may
share the launcher UID. Prevent ptrace and process injection. Verify the
trusted manager cannot execute project code, load project dependencies
or accept arbitrary commands. Do not rely on UID, GID, argv or cgroup
membership alone.

Start the trusted Node manager supervisor under the runtime UID in a
dedicated root-controlled, nondelegated system service or scope. A user
service under user.slice does not qualify. Only the exact installed
manager-operation.rb Ruby child of this pinned supervisor may issue.
Keep Herdr and untrusted panes outside this service. A child inheriting
the unit cannot use this permission through its own descendants.
Pin the boot ID and supervisor PID plus /proc/PID/stat start ticks
(field 22) independently before enabling delegation. Recheck startup
identity after every restart. Pin manager_args to the exact approved
arguments after isolated.mjs. The launcher must run /usr/bin/node
with the canonical isolated.mjs next to manager-operation.rb. Keep
each process command line within 8192 bytes including NUL separators.

After Herdr acknowledges the reserved session, a worker-lease manager
publishes the Linux foreground name pi through /proc/thread-self/comm.
Verify that Herdr sees pi on the pinned PID and that /proc/PID/cmdline
still matches every initial argument. A renamed or zero-padded command
line is refused. No title can substitute for the original launcher
identity. Recheck both the delegate and report chains after readiness.

Only the report endpoint of this exact installed chain may inspect
and retire leases through Eyes. Check the effective /proc command lines
after binstub and shebang expansion. The optional --present belongs
immediately after --json. Require the watch target from the reserved
Pi session, the manager recipient from the protected policy, and scope
all. A default self/current observation does not meet this contract.

```text
/usr/bin/node <overseer-libexec>/isolated.mjs <manager_args...>
  /usr/bin/ruby <gem_home>/bin/ace-watch --actor <recipient> --target <watch_target> --json [--present] eyes process-reports
    node <watch_command>
      /usr/bin/ruby <gem_home>/bin/ace-overseer process-reports --json --owner <recipient> --scope all
```

The node executable must resolve to /usr/bin/node at both levels.
Use the absolute command.js from the pinned ace-wake gem. Check both
Ruby binstubs resolve argv[0] to /usr/bin/ruby, including when the
shebang uses /usr/bin/env. The direct watch process, command helper
and any additional descendant have no issuer permission.

For separate cancellation, optionally pin a trusted
direct parent of manager-intake.rb in the same unit via cleanup_parent
with integer pid and start, and canonical absolute executable path.
That child can inspect and retire only.

Create /var/lib/ace-lab/worker-issuer as a durable private root directory
0700. Under /etc/lab/ace-lab/worker-issuer install bearer and owner.json
as root single-link files 0600. The bearer is a dedicated Forgejo admin
API credential. Never load it into the runtime account, project,
environment or command line. Require canonical paths and root ownership
without group or public write through every parent of code, units,
configuration, runtime and state. No writable ACLs or symlinks.

Example owner.json with synthetic identifiers. Substitute the actual
installed paths and active owner-authorized operation before activation.

```json
{
  "principal": "runner", "profile": "ordinary",
  "origin": "https://forge.example", "account": "builder",
  "repos": ["acme/project", "builder/project"], "ttl_minutes": 10,
  "boot": "boot-id", "manager_pid": 1234, "manager_start": 5678,
  "cgroup": "/system.slice/ace-manager-project.service",
  "operation": "/opt/installed/overseer/libexec/manager-operation.rb",
  "manager_args": ["--model", "zai/glm-5.4", "--thinking", "medium", "--append-system-prompt", "/opt/installed/guide.md"],
  "watch": "/opt/installed/bin/ace-watch",
  "watch_command": "/opt/installed/gems/ace-wake-0.6.0/libexec/ace-watch/command.js",
  "recipient": "overseer",
  "watch_target": "pi:aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
  "commissions": [{
    "manager": "abc.t.123", "task": "abc.t.456", "role": "worker",
    "revision": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    "expires_at": 1800000000
  }]
}
```

Pin the sorted canonical and fork names and a TTL of 1–60 minutes.
Mirror only exact active grants from trusted intake with delegate
permission, worker or bootstrap-worker role, immutable revision and
Unix expiry bounded by both policies. Each commission admits one
assignment and one POST. Hold new requests while changing policy.
Keep the identity, release and issuer available until all existing
claims have verified cleanup. Removing a ticket alone cannot revoke
a live token. Retire it first, or force recovery with workers stopped.

## Transport selection

Keep NoNewPrivileges and ProtectSystem=strict on a confined launcher.
Use socket activation below when the launcher cannot elevate. The default
transport uses sudo. Choose exactly one on both sides. Under hold, retire
all claims before changing transports since the issuer fingerprint
includes the transport. Both require the independent recovery and
deadline units below.

### Default sudo entry

Use a frozen, root-controlled installed bundle, including JSON with
duplicate-key rejection. Example root-owned 0755 operation file.
Replace all example paths with the same versioned release before use.
The command accepts no arguments. The only caller data in the clean
environment is the numeric UID assigned by sudo.

```bash
#!/usr/bin/bash -p
set -eu
test "$#" -eq 0
cd /
exec /usr/bin/env -i HOME=/root PATH=/usr/bin:/bin LANG=C.UTF-8 \
  SUDO_UID="${SUDO_UID:?}" ACE_TOOLCHAIN=installed BUNDLE_FROZEN=true \
  GEM_HOME=/opt/installed/gems GEM_PATH=/opt/installed/gems \
  BUNDLE_GEMFILE=/opt/installed/Gemfile \
  /usr/bin/ruby -rbundler/setup /opt/installed/lab/libexec/worker-issuer.rb operation
```

Example sudoers for a dedicated runner. Validate with visudo. Refuse
additional grants, inherited code loading paths, I/O recording, command
tracing, debugging, core dumps or logging of protocol contents. Only
the transient worker secret crosses the private response pipe.

```sudoers
Defaults!/etc/lab/ace-lab/worker-issuer/operation env_reset,!use_pty,!log_input,!log_output
runner ALL=(root) NOPASSWD: NOSETENV: /etc/lab/ace-lab/worker-issuer/operation ""
```

### Optional systemd socket activation

Set `transport: systemd-socket-v1` inside the trusted profile's issuer
and `"transport": "systemd-socket-v1"` at the top level of owner.json.
Omit the sudoers entry and sudo wrapper. Unknown values, missing support
and transport disagreement refuse access. The client never tries sudo
after a socket failure. No endpoint paths are configurable.

Use Linux with SO_PEERPIDFD (6.5 or later, asm-generic socket ABI),
cgroup v2 and the same PID namespace as systemd PID 1. Keep the socket
and both parent directories canonical and root-controlled, with no group
or public write on directories. By default grant socket access only to
a dedicated non-root launcher group and omit scope_admission. The
temporary scope option below is the only exception. Mode and group
limit connection attempts. Each
connection must also match a live, pinned issuer or cleanup chain.
Never bind this socket inside a model or worker sandbox.

Install ace-lab-worker-issuer.socket under the system manager. Replace
runner with the installed launcher's dedicated group.

```ini
[Socket]
ListenStream=/run/ace-lab/worker-issuer.sock
SocketUser=root
SocketGroup=runner
SocketMode=0660
DirectoryMode=0755
Accept=yes
MaxConnections=16
RemoveOnStop=yes
[Install]
WantedBy=sockets.target
```

Install ace-lab-worker-issuer@.service. The root-owned 0700 socket-entry
uses the same clean, frozen, no-argument wrapper shown above. Remove
the SUDO_UID assignment and change only the final operation argument to
`socket`. Pin the same installed release as the recovery units. Disable
I/O recording and core dumps. Ensure the unit has access to the actual
launcher /proc entries, cgroup mounts, Forgejo and the system manager.

```ini
[Service]
Type=exec
User=root
WorkingDirectory=/
ExecStart=/etc/lab/ace-lab/worker-issuer/socket-entry
StandardInput=socket
StandardOutput=null
StandardError=journal
RuntimeMaxSec=55
TimeoutStopSec=2
LimitCORE=0
NoNewPrivileges=yes
ProtectSystem=strict
ReadWritePaths=/var/lib/ace-lab/worker-issuer
```

Start the socket unit only after recovery succeeds. Each
connection starts one operation. There is no polling or self-wake.
The client checks the endpoint and SO_PEERCRED for PID 1 and UID 0
before writing. The owner checks the connecting UID and PID, obtains
the connecting process's kernel pidfd directly from the accepted socket
and verifies the live process chain before reading a single request
byte or opening the lease store or bearer. Admission checks the minimum
status privilege. Every action is then authorized separately before
and after execution and during arming. A dead connector cannot authorize
a reused PID. A changed owner policy invalidates the operation.
Use one JSON request per connection with a write half-close, at most
4096 request bytes and 1 MiB of response data. The owner limits each
transfer to three seconds. The client waits at most 60 seconds total.
A disconnect or timeout is an uncertain outcome. Preserve the ledger,
verify remote cleanup and retire the claim before retrying. Never
replay a secret to reconstruct a lost handoff. Monitor inventory size
and hold activation before status exceeds the response limit.

Verify the installed socket path, service activation and parent chain
with a disposable grant under the original launcher restrictions.
Confirm sibling connections, stale identities, altered arguments,
unauthorized paths and a substitute listener cannot obtain credentials.
Prove readiness failure, disconnect, clean retirement, crash and reboot
recovery on the target. Stop the socket during rollback and preserve
the independent deadline units through confirmed cleanup.

### Temporary admission for a pinned foreground scope

Use this opt-in only when the trusted foreground supervisor must retain
its PID, NoNewPrivileges and ProtectSystem=strict and cannot inherit a
dedicated group. Keep the system manager, root-only installed runtime,
pidfd, immutable launch arguments and nondelegated cgroup requirements.
Never add the runtime user to a global group or change Herdr privileges.

A named-user ACL permits processes with that UID to **connect** and
trigger a bounded service instance. It cannot grant an operation. A
sibling fails admission even if it stays silent. Repeated connections
can still deny service. Do not select this mode if kernel-level refusal
of connect(2) is required. Before enabling, verify that every same-UID
model, shell and worker is isolated from the host socket, manager IPC,
real /proc, handoff files and launcher memory. A 0400 handoff alone
does not protect a credential from an unconfined same-UID process.
If any untrusted host process shares the UID, hold delegation.

1. With dispatch held, verify the live supervisor PID, launch, boot ID
   and start ticks after Herdr registration. Pin its exact
   /system.slice/ace-manager-*.scope. Keep the service template above.
   Start the socket only for this scope, without enabling it at boot.
   Use SocketGroup=root and SocketMode=0600 for initial creation.
   Bind its lifetime to the exact scope with BindsTo and After in
   [Unit]. Keep RemoveOnStop=yes and MaxConnections=16. Set Backlog=16,
   TriggerLimitIntervalSec=30s and TriggerLimitBurst=64 in [Socket].
   Monitor rate-limit trips and keep dispatch held on any failed unit.
2. In root-private owner.json keep the same systemd-socket-v1 transport
   and add exactly this nested object, replacing every synthetic value.
   Read the scope directory inode and the socket device and inode in
   decimal after creation. Use absolute UTC Unix seconds and absolute
   Linux CLOCK_BOOTTIME seconds on this boot. Both deadlines must leave
   more than the entire requested TTL plus 60 seconds at issuance.
   Status and retirement require both clocks to remain inside the grant.

```json
{
  "scope_admission": {
    "cgroup_inode": 12345,
    "socket_device": 25,
    "socket_inode": 67890,
    "expires_at": 1800000000,
    "expires_boottime": 1234567
  }
}
```

3. Before granting access, arm and verify independent root-owned
   one-shot stops for the socket by the earlier deadline, accounting
   for suspend and wall clock changes. Scope exit must also stop the
   socket. These stops only remove access. They never wake an agent.
   If a reliable stop cannot be armed, leave the socket inaccessible.
4. Only on /run/ace-lab/worker-issuer.sock install the access ACL
   `u::rw-,u:<numeric launcher UID>:rw-,g::---,m::rw-,o::---`.
   Confirm root:root, 0660, single link and the exact numeric ACL using
   /usr/bin/getfacl -cpn. The issuer rechecks that ACL, the pinned
   inodes, manager and clocks. Verify that an idle same-UID sibling
   receives immediate refusal and that intake cannot issue. Exercise
   a disposable delegate, report retirement and both expiry paths.
5. On expiry, rollback, restart or rebind stop the socket, verify the
   ACL-bearing inode is gone and drain old service instances before
   replacing policy. Never reuse the previous grant. Preserve all
   independent lease cleanup units. When the scope or manager dies,
   socket-based cleanup also closes. Use independent recovery and
   reconcile native retirement before activating a successor.

## Independent revocation for both transports

Install a separate root-only 0700 service entry named cleanup in that
directory. Use the same frozen wrapper with these three substitutions.
Replace the argument count check with the following validation, the
SUDO_UID assignment with `NOTIFY_SOCKET="${NOTIFY_SOCKET:-}"`, and the
final argument operation with `"$@"`. Never grant sudo access to cleanup.

```bash
test "$UID" -eq 0
case "$#:$1" in
  1:recover|2:deadline) ;;
  *) exit 1 ;;
esac
```

Install ace-lab-worker-recover.service and enable it at boot. Start it
before manager activation. Successful startup confirms recovery of
earlier records. Failed recovery blocks new grants.

```ini
[Unit]
After=network-online.target
Wants=network-online.target
StartLimitIntervalSec=0
[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=/
LimitCORE=0
ExecStart=/etc/lab/ace-lab/worker-issuer/cleanup recover
Restart=on-failure
RestartSec=10
[Install]
WantedBy=multi-user.target
```

Install ace-lab-worker-deadline@.service. The root issuer checks boot
recovery and starts one independent instance for the durable lease ID.
The instance reads the record and signals readiness before the issuer
can persist POST intent and send the request. It wakes no agent.

```ini
[Unit]
StartLimitIntervalSec=0
[Service]
Type=notify
NotifyAccess=main
WorkingDirectory=/
LimitCORE=0
TimeoutStartSec=10
ExecStart=/etc/lab/ace-lab/worker-issuer/cleanup deadline %i
Restart=on-failure
RestartSec=2
```

## Acceptance and recovery

* Verify the installed archive, service definitions, private files,
  frozen closure, system trust store and real process lineage. Prove a
  same-UID sibling, wrong parent, stale start ticks, unauthorized task,
  alternate scope, missing recovery service and failed readiness cannot
  issue. Exercise the exact manager launch, watch and cancellation paths.
  Run report processing through the installed wrappers. Verify cleanup
  works, issuance fails and the executor has a native retirement receipt.
  Confirm altered owner, scope, Pi target and launcher arguments fail.
* Restrict the dedicated builder to canonical read and fork write.
  Verify the HTTPS admin token API supports creation (201), exact
  write:repository scope and repository readback, integer IDs and an
  empty DELETE 204 followed by absence. Keep the dedicated inventory
  within one page. No other issuer may create tokens in its namespace.
* With a disposable grant, demonstrate one handoff, no replay, immediate
  retirement, interruption after creation, deadline unit restart, issuer
  death and boot recovery. The earlier wall or boot clock deadline
  starts cleanup 20 seconds inside TTL. Monitor failures independently.
  Confirm remote removal before recycling. Verify no secrets in argv,
  logs, task records, lease files, model output or exported trees.
* A pre-POST failure may close as not-issued. A lost POST response is
  reconciled by the unique durable name. Uncertain deletion, a missing
  remote identity, a 404, damaged records or a lost deletion receipt
  require operator reconciliation. Stop dispatch, inspect the dedicated
  inventory, revoke remaining access and retain evidence. Never fabricate
  deletion proof or reset the ledger. After remote retirement the next
  launcher status clears the private local handoff. Verify slot and
  executor closure separately before reactivation.
