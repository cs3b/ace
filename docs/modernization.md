# Reviewing ACE updates

ACE gems ship short tips for existing projects. For example, a team can [try a module map](../ace-bundle/migrations/8zimby-module-context.md) or keep its current onboarding preset. Either choice completes the review of that tip.

## Start in a project

In an existing project, follow `bundle exec ace-config modernize skill` on every run, including when the list is empty. Record this in the project's upgrade procedure. A local `$as-ace-modernize` can start the process if it reads the installed guidance after updating. Named sync preserves older copies and local overrides. See the [refresh guidance](../ace-handbook/migrations/8zimby-baseline.md).

You can also launch the packaged instructions with `bundle exec ace-config modernize run codex`. The latter needs `ace-llm` and a configured interactive provider.

For an older project with neither command nor skill, give your agent this prompt.

> Update this project's ACE gems within existing constraints, preserve local choices and unrelated dependencies, then read and follow `bundle exec ace-config modernize skill` here.

The prompt assumes the project's bundle includes `ace-handbook`. If missing, include it in the project's development tools. For ordered review and repeat adoption checks use `ace-handbook` 0.39.1 or later with `ace-support-config` 0.20.0 or later. With explicit version pins, check with the project owner before relaxing them.

The agent updates the ACE gems together, including indirect dependencies, and reviews the advice. It can apply any useful parts. It checks actual project changes and prepares a PR following the project's own process. Merging stays with the project.

To add only this skill to an existing project, run `bundle exec ace-handbook sync --skill as-ace-modernize`. A full sync can remove skills outside the registered inventory. See [how to register this one skill](../ace-handbook/docs/usage.md) if you regularly run a full sync.

## Review without an agent

Run the CLI in the project's bundle. Listing and reading do not write files.

```sh
bundle exec ace-config modernize
bundle exec ace-config modernize show ace-bundle.module-context
bundle exec ace-config modernize mark ace-bundle.module-context --revision 3
bundle exec ace-config modernize finish
bundle exec ace-config modernize status
```

Use the revision you read. `list --json` returns the short headers. `status --json` lists the selected ACE gems with installed, previous and reviewed versions.

- On first use, all tips shipped by the selected gems are new. No version history is inferred from the lockfile.
- `mark` records only the last reviewed revision for that ID, even if the project kept its current setup. Only a higher revision resurfaces.
- The last tip for a gem advances its reviewed version. `finish` also records versions with no new advice. Unread tips stay on the list.
- Commit `.ace/config/modernization.yml` with the project. Git keeps the history. Changing `Gemfile.lock` alone leaves this file untouched.

## Verify adoption

An empty list means no unread suggestions were found. A project may still have a proposed map awaiting approval. Check the effective configuration and local workflows. Compare the installed skill with any local copy after updating. Preserve overrides.

For selective context, review the [startup index](../ace-docs/migrations/8zitz7-tools-index.md), [module map](../ace-bundle/migrations/8zimby-module-context.md), [planning inputs](../ace-task/migrations/8zpcuq-task-planning.md) and [assignment steps](../ace-assign/migrations/8zppay-selective-context.md) in order. A small project can keep a named preset. Use `ace-config modernize show ID` to revisit a reviewed tip.

Report the evidence in the PR or handoff. For example, a project may retain its explicit step 000 preset, verify inline planning with a real task and defer map activation pending owner approval. Do not add adoption flags to the per-gem history.

## Review order

The CLI orders unread tips across installed gems. It considers `after` first, then the oldest available six-character B36TS (UTC, 2sec, year zero 2000), then the full ID. Older unprefixed files sort first among independent tips. Parallel branches may share timestamps. A rename or tie never changes review history.

Use `after` only when reading another tip first helps. A review counts even if the project keeps everything unchanged. Missing references are advisory. A cycle is listed together in timestamp and ID order. Duplicate IDs are ambiguous and skipped with a warning until corrected. Other tips remain available. A new revision only resurfaces its own ID.

## Writing a tip

While implementing a change, consider what another project could do with it. If there is a useful suggestion, put one independent topic in `migrations/<b36ts>-<topic>.md` inside the gem. A stable ID starts with the gem name.

From a local package or the monorepo, run `ace-config modernize new ace-bundle module-context` for a new topic (this example already exists). The authoring bundle needs `ace-b36ts`. Fill the placeholders before release. Keep the original timestamp on later revisions. Each revision should make sense to projects that skipped releases. Optionally add `after` as a list of full IDs from any gem.

```markdown
---
id: ace-bundle.module-context
revision: 3
after: [ace-bundle.baseline, ace-docs.tools-index]
introduced_in: "0.46.0"
published_in: "0.47.3"
title: Verify module ownership before enabling selective onboarding
---

If your project has distinct modules, preview a map before adopting it.
Explicit presets such as `project-base` keep their meaning.
```

Keep the ID when renaming the file. Increase the integer revision when the recommendation changes. Leave it alone for wording fixes. `introduced_in` names the first feature version or the baseline snapshot. `published_in` names the first gem version carrying this revision. Quote versions and keep the tip in later gem packages for projects skipping releases.

Link the tip in the package changelog and include `migrations/*.md` in the gemspec. Review and release prompts are advisory. A change with no useful project action needs no file or declaration. The [inventory](modernization-inventory.md) records the first review of existing packages.
