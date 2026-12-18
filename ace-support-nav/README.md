<div align="center">
  <h1> ACE - Support Nav </h1>

  Protocol-aware navigation and resource discovery for ACE handbook content.

  <img src="../docs/brand/AgenticCodingEnvironment.Logo.XS.jpg" alt="ACE Logo" width="480">
  <br><br>

  <a href="https://rubygems.org/gems/ace-support-nav"><img alt="Gem Version" src="https://img.shields.io/gem/v/ace-support-nav.svg" /></a>
  <a href="https://www.ruby-lang.org"><img alt="Ruby" src="https://img.shields.io/badge/Ruby-3.2+-CC342D?logo=ruby" /></a>
  <a href="https://opensource.org/licenses/MIT"><img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-blue.svg" /></a>

</div>

> Works with: Claude Code, Codex CLI, OpenCode, Gemini CLI, pi-agent, and more.

`ace-support-nav` powers the `ace-nav` CLI with cascade-aware URI resolution across project, user, and gem sources. It supports built-in protocols (`wfi://`, `guide://`, `tmpl://`, `skill://`, `prompt://`) and extensible command protocols like `task://` for tool delegation, with override targeting, wildcard discovery, and fast cached lookups.

## How It Works

1. Accept a protocol URI (e.g., `wfi://setup`) and search project, user, and gem handbook sources in cascade order.
2. Apply extension inference and override targeting (`@project` for repo `.ace-handbook/`, `@user` for `~/.ace-handbook/`, `@gem` for a specific gem's bundled handbook) to locate the best match.
3. Return the resolved path, content, or a list of candidates for wildcard and prefix patterns.

## Use Cases

**Resolve ACE resources without memorizing file paths** - run `ace-nav resolve wfi://setup` or `ace-nav resolve guide://configuration` to locate workflows, guides, templates, and skills through protocol URLs instead of raw paths.

**Target the right override layer explicitly** - use `@project`, `@user`, or specific gem aliases (e.g., `wfi://@ace-git/setup`) to bypass cascade ambiguity when multiple sources provide the same resource.

**Discover matching resources quickly** - use wildcard and prefix patterns like `ace-nav list 'wfi://*test*'` or `ace-nav resolve prompt://guidelines/` to browse available content across all handbook sources.

**Find one task spec** with `ace-nav resolve task://083`. The packaged protocol invokes [ace-task](../ace-task) with `show --path --require-unique`. Install a matching version of that gem alongside Nav. If a shortcut matches several tasks, supply the full ID. The URI accepts a task reference only. For content or a tree view, use `ace-task show 083 --content` or `ace-task show 083 --tree`. Installed mode uses the selected RubyGems launcher and ignores local protocol overrides. In development, project protocols take precedence.

**Load resolved content into agent workflows** - pair with [ace-bundle](../ace-bundle) to fetch and embed resources discovered through `ace-nav` into agent context for skills and workflows.

## Quick Start

```bash
ace-nav resolve guide://markdown-style             # Resolve a guide path
ace-nav list 'wfi://*test*'                        # Browse candidate workflows
ace-nav sources                                    # List all registered sources
ace-nav create wfi://setup ./tmp/setup-copy.wf.md # Create from URI into a file
```

Expected user-facing success criteria for this journey:
- `resolve` returns a usable path for the requested resource.
- `list` and `sources` return actionable entries for follow-up commands.
- `create` writes the requested file at the provided target path.

## Testing

Use the restarted lane model for this package:

```bash
ace-test ace-support-nav       # fast deterministic lane (default)
ace-test ace-support-nav feat  # deterministic feature lane
ace-test ace-support-nav all   # fast + feat
ace-test-e2e ace-support-nav   # retained workflow-value scenarios only
```

---

[Handbook](handbook/) | Part of [ACE](https://github.com/cs3b/ace)
