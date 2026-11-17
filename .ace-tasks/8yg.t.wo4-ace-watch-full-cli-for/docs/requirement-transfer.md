# Requirement transfer verification

Source: /lab/ace/docs/decisions/ADR-035-cli-first-wake-core.md
Source SHA256: `cad190a58e0ac7cea7869913681b1f84f267068cb9fecde9cc24ff0bc3a3b686`.
Destination: docs/cli-core-design-input.md in tool-minted task 8yg.t.wo4.

Verified before source deletion: the entire source from Context through References
is preserved verbatim after reversing relative-link relocation. Only the source's
ADR heading/status is excluded. No requirement paragraphs were dropped.

Binding overrides are explicit in the destination header and behavioral spec:
public CLI ace-watch; all agents; compatibility of the existing gem where needed;
a before implementation of b; fresh reviewed release and installed proof for c.

Coverage: full command inventory; harness-independent core; one state owner;
locking/concurrent ACK; foreground/attached lifetime; exact revisions; presentation
vs delivery vs acceptance; model-session boundaries; budgets; source failure/recovery;
report-owner receipts/retry/resume; secret redaction; mount/watch races; installer
and readiness changes; immutable artifacts; CLI/Pi/installed evidence separation.

One new flat capability task covers implementation through installed acceptance.
Existing xnx owns the current release handoff; imq owns stage-3 economical-Eyes
acceptance; cvy remains the unrelated later role/capability followup.
