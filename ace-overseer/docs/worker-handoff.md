# Ordinary worker handoff

The installed manager may request the existing delegate operation for
an owner-authorized worker or bootstrap-worker. Only the trusted host
launcher can issue, inspect or revoke a lease. Neither manager nor
coworker receives an issuer command or a choice of profile, account,
repository, origin, TTL, paths or lease ID. Privileged review,
verification and integration require their own independently approved
grants. An ordinary grant cannot adopt, approve or merge a revision.

## Activation prerequisites

Apply [manager isolation](manager-isolation.md) and
[coworker isolation](managed-isolation.md) first. Do not enable this
path with unconfined same-UID sessions, an untrusted runtime, writable
host command paths, shared host sockets in worktrees, shared Git
metadata in the executor, or a credential in any exposed tree.

Install and verify the [protected Forgejo owner](../../ace-lab/docs/protected-forgejo.md)
before enabling worker commissions. The installed manager refuses the
legacy password issuer. Local expiry and remote deletion are distinct.
The operator must demonstrate independent deadline and boot cleanup,
including failure after a remote create. The worker launcher installs no
host services. Keep delegation disabled until these checks pass.

The forge must restrict the builder to read access on the canonical
repository, publishing to its own fork and ordinary PR creation.
Enforce branch restrictions, independent review and merge protection
on the server. Validate the required API permissions on the target
forge independently. Broader token scopes are refused.

## Installed runtime compatibility

Install the matching ace-lab and ace-overseer artifacts together, including
the packaged worker-relay.mjs helper. Pi 1.6.0 declares Node >=22.19.0.
Use the installed Node runtime with the pinned SDK.
The executable always enters startup without depending on import.meta.main.
Validate the installed CLI and pinned Pi SDK together before rollout.

The general ace-lab dependency range alone cannot establish compatibility.
An earlier 0.16.3 Forgejo provider accepted redirects as deletion.
Before enabling worker handoff, the trusted host can run the following
read-only check in the installed Ruby environment with the profile name
from the manager policy.

```sh
ruby -race/lab -race/lab/auth -race/lab/auth/protected_forgejo/client -e '
  auth = Ace::Lab::Auth::ProtectedForgejo::Client.new(Ace::Lab::Auth::Service.new.config, ARGV.fetch(0))
  abort "incompatible lease runtime" unless auth.respond_to?(:revocation_evidence) &&
    auth.revocation_evidence(profile_name: ARGV.fetch(0)) == "forgejo-delete-204-v1"
' ordinary
```

The same check runs before issuance and retirement. Preserve existing
claims, private directories and the original issuer configuration across
upgrades. A compatible runtime can resume an otherwise valid live claim
and perform a verified retirement. A prior revoked status without
`cleanup.evidence` equal to `forgejo-delete-204-v1` does not prove deletion.
Retain that history and have the trusted issuer owner reconcile the
remote identity before migration. Never synthesize proof, delete claims
or use forced closure to bypass this check. A local refusal before token
issuance is recorded separately as `not-issued`.

## One-time host configuration

* Configure a dedicated worker profile in the trusted ace-lab
  authorization document. Require provider forgejo, roles [worker],
  principals containing just the runtime account, repos containing
  exactly the canonical and builder fork names, scopes [write:repository],
  expiry_mode host-revoke, and a bounded ttl_minutes. The issuer url and
  account must match the manager's HTTPS origin and builder account.
  Set issuer mode to forgejo-owner-v1. Only mode, url, account and an
  optional transport of systemd-socket-v1 are accepted. For launchers
  with NoNewPrivileges, configure socket activation in both the profile
  and protected owner. Protect the policy, lease store and handoff directory
  outside every project, runtime and slot directory. Do not share a
  profile or issue independently against it.
* Point the installed project's worker environment file at worker.json
  in an otherwise dedicated, initially empty directory owned by the
  runtime UID and mode 0700. Use a separate directory for each project.
  Keep this durable directory disjoint from all exposed trees. No
  operator-written token or assignment file belongs there.
* Add the following worker_lease object to the existing manager policy,
  using the authorized profile and public repository identities.

```json
{
  "worker_lease": {
    "profile": "ordinary",
    "repo": "org/example",
    "fork": "builder/example",
    "account": "builder",
    "base": "main",
    "origin": "https://forge.invalid"
  }
}
```

Use the ordinary owner intake transition for each new item. Authorize
delegate and any required report processing explicitly. Both the
commission and manager policy must outlive the requested lease. An
existing active authorization must be revoked before replacement.
Changing the worker_lease object invalidates the commission binding.

## Lifecycle and failure handling

The role directory lock serializes slot changes. Before requesting a
lease the launcher records the exact manager, authorization, project
task, assignment, role, issuer and checkout. It creates a separate Git
common directory with one linked entry, the commissioned branch,
the canonical origin and a private index from the canonical commit.
Fresh checkouts use the approved fork account for Git author and committer
defaults, for example `lab-builder <lab-builder@lab.invalid>`. This public
attribution grants no authority. Existing assignment metadata is preserved.
Host Git never imports the sandbox's config, refs or hooks. Recovery
uses the same assignment's metadata. Transfer work through the fork.

An interrupted preparation can retry only its exact correlation.
The installed Auth service reconciles uncertain issuance before a new
request. The slot stores a credential reference. Only the supervisor
opens the 0400 handoff and checks the slot and token on every request.
Changing the slot, deleting the handoff or reaching the local deadline
stops new relay operations. The supervisor rechecks authority after
request body collection, immediately before dispatch. A request already
sent upstream cannot be recalled. Expiry and Auth reconciliation do
not end local execution or free the role. An expired or missing live
lease cannot silently renew an executor.

The supervisor requires /usr/bin/flock and Bubblewrap --sync-fd. A
private worker.lock descriptor stays locked throughout the sandbox
lifetime. Keep it and worker-owner.json in the protected role directory.
The latter preserves ownership if the routing file disappears. Missing
or inconsistent evidence blocks reuse. Never activate this version
against a previous untracked worker. Retire old workers first.

Report retirement verifies native pane closure, release of the sandbox
lock and remote revocation before freeing the role. The Forgejo provider
requires an empty HTTP 204 on DELETE. A 404 can hide an issuer refusal
or a pending issue. It cannot resolve a lost DELETE, even for a known
lease. Preserve uncertain state until the host confirms cleanup.
Authenticated owner revocation disables new requests first and then
retires the exact executor. Reconcile an unknown terminal, orphan
receipt, missing slot, expired policy, damaged ledger, changed issuer
or uncertain provider response with the host owner. Preserve the
worktree and private role directory until the executor and the remote
token are independently accounted for. Never delete a record to make
a role available. Keep configuration stable until retirement completes.

Run `../bin/ace-test fast` from ace-overseer. The synthetic lifecycle
tests use the real Auth store and handoff with an in-memory provider.
The namespace test checks that Pi cannot read the credential. These
tests exercise no live account, protected merge or remote service.
