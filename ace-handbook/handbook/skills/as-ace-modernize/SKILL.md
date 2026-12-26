---
name: as-ace-modernize
description: Update a project's ACE gems and review new suggestions from those gems. Use when asked to modernize an ACE project.
# bundle: no-fork
# agent: general-purpose
user-invocable: true
allowed-tools:
  - Bash(bundle:*)
  - Bash(ace-handbook:*)
  - Read
  - Glob
  - Grep
  - Write
  - Edit
source: ace-handbook
skill:
  kind: capability
---

Work in the client project. Read its instructions and preserve its overrides, local skills and deliberate choices. Run the commands below with `bundle exec` in a bundled project, following any local toolchain rules.

1. Check the working tree. Get installed ACE gem names from `ace-config modernize status --json` or the project's bundle on first use. Update them together, including indirect ones, to their newest jointly compatible versions with `bundle update --conservative <ACE gem names>`. Inspect the diff. Ask before changing explicit constraints, unrelated dependencies or project policy. Keep working on independent changes while awaiting an answer.
2. After updating, read `ace-config modernize skill` once for the installed guidance. Continue from the review step without restarting. If this skill is absent locally, install only it with `ace-handbook sync --provider agents --skill as-ace-modernize`. Preserve overrides. Check that the project's active skills resolve as intended.
3. Run `ace-config modernize list`. Follow the listed order. An `after` reference means to consider the other tip first, even if you decide to skip its changes. Continue through missing references or cycles. Read each new suggestion on demand with `ace-config modernize show ID`. Apply whatever helps this project, in whole, in part or not at all. Once considered, run `ace-config modernize mark ID --revision N` with the listed revision even if you changed nothing. Leave unread suggestions pending.
4. Run `ace-config modernize finish` even for an empty list, then `ace-config modernize status`. Let the CLI maintain the record.
5. Check adoption even when the list is empty. Reviewed revisions record consideration only. Inspect the active configuration and local instructions for the affected workflows and any previously deferred decisions. Reopen relevant tips with `ace-config modernize show ID` as needed. Keep approved choices. Never infer permission to activate a proposed map from review history.
6. Verify changes with project checks. For context changes, rehearse one authorized task through onboarding, loading and planning. Compare actual required inputs with the preview where available. Use an isolated copy for failure cases. Respect protected access and avoid triggering a model or replaying side effects during verification.
7. Report each affected area as applied, already active, retained, deferred or unverified. Give evidence from checks and name pending decisions in the PR or handoff. Keep this separate from CLI history. Prepare a verified PR using the project's review process. Leave a draft if a necessary decision is pending. Skip an empty PR. Stop before merging.
