# Installed Linux coworker isolation

Installed workers, reviewers, verifiers, integrators and both bootstrap
commissions use the packaged `libexec/pi` supervisor. It runs the whole
Pi process and its tools in Bubblewrap with private process, mount and
network namespaces. Only the supervisor opens the role policy and provider
login during dispatch. The Herdr environment contains paths and launch
settings. Pi and fj see dummy keys. The installed model is zai/glm-5.4 with
requested thinking medium. In the offline Pi 1.6.0 test with the custom
model registry, Pi reported medium and sent enabled thinking with
clear_thinking false. The SDK omitted reasoning_effort on the wire.
This differs from a registry mapping medium to high. Verify provider
support before rollout. The test makes no claim about server-side effort.

The supervisor reserves a fresh Pi 1.6 session with a version 3 header.
Its UUID, filename and canonical cwd are fixed before startup. Both fresh
and resumed launches pass the exact file via --session. The supervisor
keeps the path reservation outside the mount and publishes its Pi process
name only after Herdr acknowledges the bound startup report. The relay preserves Pi's startup or resume reason, session
reference and sequence. Herdr still owns interactive readiness. Require the
matching native session before submitting a coworker prompt, including
after recovery. Keep Bubblewrap's separate terminal session enabled.

## Required host boundary

**Do not activate any grant while any unconfined model tool, including
a manager or advisor, runs as the credential reader or can command that
account's shell or Herdr instance.** A private file mode and a clean
environment cannot isolate a shared UID. This package isolates the
listed coworker sessions and [installed managers](manager-isolation.md).
The operator must first isolate every
other model session or provide a separately protected execution account
with a dedicated Herdr instance and a narrow, trusted submission channel.
The latter requires host-side provisioning outside this package. No
such channel is installed here. Keep grants absent if this boundary is
unavailable, including during recovery.

## Provisioning contract

Use a protected installed release with /usr/bin/node supporting
`import.meta.dirname`, /usr/bin/bwrap, user namespaces, the installed Pi
SDK under /usr/local/lib/node_modules/@earendil-works/pi-coding-agent,
/usr/lib/git-core/git-remote-http, the release bin directory first in session_runtime.path and the installed
extensions under the release's pi-extensions. Install the matching
ace-git-forgejo. Verify all mounted runtime directories contain only public
software. The launch refuses missing isolation dependencies or old
unrestricted session receipts. Coordinator and advisor launches are
outside this boundary.

Use the installed Bundler layout `<bundle>/ruby/<ABI>` for GEM_HOME.
The binstubs select the release Gemfile relative to their directory.
The launcher mounts the public Gemfile and Gemfile.lock individually
read-only and requires canonical, single-link regular files. Keep secrets
out of both files. The packaged configuration freezes only this bundle.
Host Bundler settings stay outside the sandbox. Development commands
can select the checkout's separate Gemfile and local settings.

Each managed role's manifest environment_files path now selects a private
0600 JSON policy for **one active assignment**. Unset the grant before
changing commissions. Never copy a policy into a worktree or command
line. The issuing operator must bind the trusted account and exact origin
to its scoped token, pin the approved provider endpoint and issue short
expirations. The supervisor appends /v4/chat/completions to the provider
prefix. Keep the existing private provider login in session_runtime.credentials.
The following synthetic example is expired.

```json
{
  "role": "worker",
  "commission": "worker",
  "assignment": "assignment-1",
  "expires_at": 1,
  "worktree": "/projects/example/.ace-wt/task",
  "git": "/private/assignment-1/git",
  "provider": "https://provider.invalid/api",
  "origin": "https://forge.invalid",
  "account": "builder",
  "token": "synthetic-only",
  "repo": "org/example",
  "fork": "builder/example",
  "branch": "candidate",
  "base": "main"
}
```

Use the commissioned name in commission. For reviewer and bootstrap-verifier
use role verifier. For bootstrap-worker use role worker. Review and integration
policies require integer PR number in `number` and full lowercase approved
SHA in `head` for writes. An integrator also needs `method` set to the
commissioned merge, squash or rebase strategy. Issue that grant only after
the independent approval, test, scope and dependency gates pass. Require
server-side merge protection and enforcement of head_commit_id. No task,
report or environment variable inside the namespace can issue a grant.

The operator must provision a **dedicated, credential-free Git common
directory** outside the project, with linked metadata for this worktree.
Use an absolute path ending in /<assignment>/git. Include precisely one
worktrees entry matching the worktree's .git pointer, with commondir
pointing to ../.. and gitdir pointing back to that worktree's .git file.
The common directory must be disjoint from all configured projects,
runtime and protected files. It appears inside at the project's .git path. Never point it at shared
metadata or use alternates into a host repository. Transfer verified
commits through the approved fork. Treat workspace data as untrusted,
including hooks, links, configs and executables. Use a clean workspace
without host sockets, hardlinks to private files, nested host mounts,
other credentials, or existing secret-bearing transcripts. Keep host
commission records under .ace-local/coworker/prepare. The namespace pins
the worktree, .ace-local and coworker separately so their names cannot
be replaced. It mounts prepare and the .git pointer read-only. Only
single-link regular files are supported in prepare. Do not execute
workspace code on the host. See [ordinary worker handoff](worker-handoff.md) for automatic
provisioning of a preauthorized worker. All other grants require
separate provisioning. Never import untrusted Git metadata.

## Repository-only identities and drafts

The issuer supplies the canonical HTTPS origin and the token account.
The sandbox receives the public ACE_LAB_FORGEJO_ORIGIN and
ACE_LAB_FORGEJO_ACCOUNT fields from that policy. Formal approval checks
the actual forge review identity and commit. The integrator reads the
independent review using its own grant. No user API scope is required.
A worker also receives ACE_LAB_FORGEJO_FORK, the approved fork URL.
Create with `--head-repo "$ACE_LAB_FORGEJO_FORK" --no-draft`.
If the commissioned pull request is already a draft, keep publication
open and request a transition from the owner. The relay refuses edits.

## Scope and rollout checks

The private loopback endpoint forwards smart HTTP reads, builder fork
writes to the approved account, selected PR operations and the fixed
model route. Use .git suffixes for Git URLs. Forgejo API requests use
ace-git-forgejo. Arbitrary network commands and direct fj network
operations have no egress. The HTTPS helper preserves the declared remote
for server discovery. Enforce any branch restrictions at the forge.
Model requests must use streaming and receive a complete text/event-stream
with JSON choice frames and a final [DONE] marker. Other formats are refused. The two Herdr reports target this pane only.
The relay buffers up to 64 MiB per body and checks complete replies before
delivery, so streaming output arrives after completion. Trusted upstreams
must never reflect credentials into generated or encoded content.
Revoke a running grant by terminating the supervised process and revoking
its token. Expiration rejects new upstream requests. A changed policy
requires fresh authorization and a new launch.

Run the two fast package suites from their directories using
`../bin/ace-test fast`. For the additional Pi SDK checks install
@earendil-works/pi-coding-agent@1.6.0 under the repository's ignored
.ace-local/sdk prefix. The namespace test loads its read tool,
ModelRuntime and SessionManager on start and reopen when present.

Before enabling a role, independently validate the actual installed
Herdr terminal, session interruption and recovery, assignment report
delivery, Git handoff, scoped Forgejo operations, protected merges
and cleanup in an isolated replica. Offline synthetic tests do not attest
to any deployed permission or external service.
