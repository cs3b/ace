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
2. If the project lacks this skill, run `ace-handbook sync --provider agents --skill as-ace-modernize`. Continue in this session. The installed instructions are available through `ace-config modernize skill`.
3. Run `ace-config modernize list`. Follow the listed order. An `after` reference means to consider the other tip first, even if you decide to skip its changes. Continue through missing references or cycles. Read each new suggestion on demand with `ace-config modernize show ID`. Apply whatever helps this project, in whole, in part or not at all. Once considered, run `ace-config modernize mark ID --revision N` with the listed revision even if you changed nothing. Leave unread suggestions pending.
4. Run `ace-config modernize finish` even for an empty list, then `ace-config modernize status`. Let the CLI maintain the record.
5. Verify the actual project changes using the project's own checks. Follow its review process and prepare a verified PR ready for merge. If a necessary decision is pending, leave a draft and identify it. Skip an empty PR. Stop before merging.
