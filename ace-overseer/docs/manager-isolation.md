# Installed manager isolation

The installed lab and project managers run Pi inside private Bubblewrap
namespaces. Their working directory is empty. The only tools are
`ace_eyes` and `ace_manage`. The trusted supervisor owns the provider
connection, the scoped lifecycle relay and an adapter to the packaged
ACE commands. A manager cannot select an executable, use a project
binstub, inject terminal input, access host files or invoke the issuer.

Use the [coworker boundary](managed-isolation.md) prerequisites. Never
activate grants with unconfined same-UID model tools, including legacy
managers, advisors and other clients of the same Herdr instance. Keep
the installed runtime, dependencies, extensions, host shell, repository
configuration, private coordination state, policy files and credentials
outside untrusted control. Only mount credential-free runtime trees.
The host owns the canonical project and its Git metadata. Do not use
project hooks, filters, plugins, aliases or custom command providers
that can execute untrusted code in a management operation. Only the
isolated coworker may execute project code.

## Host configuration

Map each manager role in the installed manifest environment_files to a
separate private JSON policy of mode 0600. The sample expires in the past.

```json
{
  "role": "project-overseer",
  "root": "/projects/example",
  "home": "/private/owner",
  "provider": "https://provider.invalid/api",
  "recipient": "overseer",
  "captain": "captain",
  "hold": true,
  "issuer_uid": 1000,
  "expires_at": 1
}
```

For the coordinator use lab-overseer and the coordinator's actual root
and recipient. Pin the names to existing HITL mappings. Supply the
standard installed runtime, Node at /usr/bin/node, Pi 1.6.0 with its
node_modules tree, and the packaged ace-wake and Herdr extensions
under pi-extensions beside the first runtime bin directory. The model
is zai/glm-5.4 with explicit medium thinking requested. Eyes must cover
all incoming events for that recipient. A policy or Eyes file change
requires a new launch. Reuse verifies the live foreground supervisor
and reserved Pi transcript. A confirmed exit permits a fresh start
with the same durable owner records. Preserve uncertain sessions.

With `hold: true`, the manager still receives its first prompt and records
readiness. The attached runner continues observing at the configured cadence.
Eyes and subscription events stay pending without automatic prompts or wake
charges. Launch a new manager with `hold: false` to deliver eligible work.
The hold belongs to that launch and does not change the actor configuration.

## Owner intake

Only an authenticated owner process with the configured Unix identity
and installed runtime may commission ordinary work. It runs from the
canonical root with ACE_TOOLCHAIN=installed, ACE_MANAGER_POLICY set to
the manifest-selected policy, and ACE_MANAGER_DIGEST set to the SHA256
of Ruby JSON.generate of the parsed policy. Pass one JSON object on
standard input to the installed gem's `ruby libexec/manager-intake.rb`.
The caller must validate its own upstream identity and scope. No chat
text, HITL tag, public task, pending status or model instruction is an
authorization. Keep this entry point inaccessible to every model.
No background intake receiver is installed.

1. Supply operation `inspect`, owner set to the configured recipient and
   manager set to the exact private manager ID. This returns manager,
   task and revision for an eligible project task with matching roles.
2. After independent owner authorization, submit those three fields,
   owner, operation `authorize`, actions as a nonempty subset of
   `delegate`, `handoff`, `process-reports`, and integer expires_at in Unix
   seconds within the policy lifetime. Retain the returned receipt.
3. Revoke using owner, manager, operation `revoke` and the active receipt
   revision. A fresh decision requires a fresh inspection. Revocation
   blocks future actions. With [ordinary worker handoff](worker-handoff.md)
   enabled it also revokes and retires the bound ordinary worker.
   Retire separately provisioned credentials and executors separately.

Each commission binds one goal, role sequence, owner and project.
During first provisioning the locked transition accepts only the new
Git worktree at the configured .ace-wt/t.<suffix> or .ace-wt/ace-t.<suffix>
path, verifies its reverse registration
and branch and binds its metadata. Other layouts need reconciliation.
A changed goal, hold, foreign checkout, expired decision or missing
authorization blocks effects. The manager never receives approval or
merge authority. Privileged coworker grants require separate gates.

Intake projects eight current records per category per page and accepts
exact IDs. Legacy records can be observed without becoming eligible.
Secret-marked HITL bodies are unavailable. Keep actual credentials out
of task, report and HITL content. Questions and reports go only to the
configured Captain. Delivery uncertainty requires reconciliation.
Report processing and delegation require active observation. Retain the
existing in-process Wake loop and attached runner.

Run `../bin/ace-test fast` from ace-overseer with the offline SDK fixture
described in the coworker guide. Before activation independently verify
both scopes, retained-shell recovery, authorization and revocation,
real HITL delivery, assignment lease handoff and worker retirement in
an isolated installation.
