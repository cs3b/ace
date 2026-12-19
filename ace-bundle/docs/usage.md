---
doc-type: user
title: ace-bundle CLI Reference
purpose: Documentation for ace-bundle/docs/usage.md
ace-docs:
  last-updated: 2026-12-18
  last-checked: 2026-03-21
---

# ace-bundle CLI Reference

Complete command reference for `ace-bundle`.

## Installation

```bash
gem install ace-bundle
```

## Synopsis

```
ace-bundle [INPUT] [OPTIONS]
```

INPUT can be a preset name, file path, or protocol URL:
- Preset: `project`, `base`, `code-review`
- File: `./config.yml`, `/path/to/context.md`
- Protocol: `wfi://task/plan`, `guide://workflow-context-embedding`

## Project context map

Use a map to keep required project rules and state visible while fetching module
material only when relevant. Only enable it in a trusted checkout. Review the
commands and required sources in `.ace/bundle/context.yml` before committing it.
ACE never installs this file from defaults. Removing it restores the existing
`project` preset for `--onboard`. A malformed map stops the load.

```sh
ace-bundle --onboard
ace-bundle --preview --changed packages/core/src/index.ts --format json
ace-bundle --module menu --view ui
ace-bundle --changed apps/menu/page.ts --changed packages/core/src/impl.ts
ace-bundle project
```

The example below uses the file and command subset of bundle sections. Replace
the example paths with exact project-relative paths. Only ownership and contract
patterns support globs. Mapped sections do not interpret templates, protocols,
nested presets or inline content.

```yaml
bundle:
  map:
    required: [base]
    modules:
      menu:
        description: Customer menu
        paths: ["apps/menu/**"]
        required: [menu-guide]
        links: [docs/decisions.md]
        manifest: apps/menu/package.json
        publication: [core]
        views:
          ui: [screens]
          architecture: [interfaces]
          implementation: [interfaces, screens, checks]
          tests: [checks, screens]
      core:
        description: Shared types and entry points
        paths: ["packages/core/**"]
        contracts: [packages/core/src/index.ts]
        manifest: packages/core/package.json
        required: [interfaces]
  sections:
    base:
      files: [AGENTS.md]
      commands: ["git status --short --branch"]
    menu-guide:
      files: [apps/menu/README.md]
    interfaces:
      files: [packages/core/src/index.ts]
    screens:
      files: [apps/menu/page.ts]
    checks:
      files: [apps/menu/page.test.ts]
```

- `--onboard` loads the base and the directory. Explicit ordinary presets such
  as `project` retain their full behavior even when a map exists.
- Repeat `--module` or `--changed` to take the union. Unowned paths remain
  visible. Ambiguous paths select every matching owner. Only a change matching
  both the owner's paths and contracts adds direct consumers. ACE reads the
  declared package manifests for that check. It matches package names against
  dependencies, devDependencies, optionalDependencies and peerDependencies,
  and also follows consumer-side `runtime` and `publication` module IDs one hop.
- `--view` adds sections to the required ones. Use UI for screens, architecture
  for interfaces without tests, implementation for code with tests and tests
  for checks with the code they exercise. A view alone selects all modules
  declaring it. With an explicit scope, modules missing that view keep only
  their requirements and appear under `unavailable_view`.
- `--preview` prints only metadata. File sizes come from the filesystem.
  Command sizes are unknown until execution. Check missing links, overlaps,
  duplicates and omitted modules before expanding. Links never load bodies.
  A selected missing file, failed command or truncated result stops expansion.
  Exact byte counts after expansion measure source and command output, excluding
  formatting. Matching resolved files and identical commands appear once.
- Mapped output defaults to Markdown on stdout. Use `--format json` for structured
  data. Preview is stdout-only. Keep selection separate from compression,
  `--inspect-config`, positional inputs and protected assignment or task loads.
  The Ruby loader requires explicit `allow_commands: true` to execute commands.

### Review a proposal

Run `ace-bundle --propose-map` in the project. Add `--format json` for the
`rules`, `gaps` and `draft` fields. The command writes only to stdout.
It checks local `.ace/bundle/presets/project.md` and `project-base.md` as
data. It never loads a composed preset or runs a section command. An existing
map gets a validation preview instead of a replacement. Inspect it with
`--preview`. Invalid maps and unavailable required inputs stop that preview.

1. Compare both presets with the source locations in the report. List positions
   start at one. Exact readable files and local `AGENTS.md` start in the required
   core. A missing starter or TODO cannot displace a project-only rule.
2. Resolve every gap. Review inline and body rules and move applicable ones into
   required files. Inspect nested presets, inherited defaults, templates, globs
   and commands separately. Carry over trusted state checks deliberately.
   If aliases or unsupported YAML types prevent a safe read, review the entire
   flagged preset manually. Duplicate keys and invalid YAML stop inspection.
   The Markdown example wraps an incomplete draft under `draft` to prevent
   accidental activation. Never install the whole report as a map.
3. Review links to common guides and package.json workspaces (literal directories
   or a final `/*`) and top-level `name/name.gemspec` packages. Gemspecs are
   linked without evaluation. Identify actual owners, contracts and consumers. Only move a
   core file to on-demand navigation after accounting for its required rules.
4. In a disposable checkout, try the reviewed `bundle` document at
   `.ace/bundle/context.yml`. Compare `--preview`, `--onboard`, a real
   `--changed` case and explicit `project`. Remove a required file and check
   the load fails. Activate only with project approval. Decline by doing nothing.
   Processing the corresponding modernization tip records review only.

## Options

### Input Options

| Option | Alias | Description |
|--------|-------|-------------|
| `--preset` | `-p` | Load from preset (repeatable for merging) |
| `--presets` | | Load multiple presets (comma-separated) |
| `--file` | `-f` | Load from file (repeatable) |

### Output Options

| Option | Alias | Description |
|--------|-------|-------------|
| `--output` | `-o` | Output mode: stdio, cache, or file path |
| `--format` | | Output format: markdown, yaml, xml, markdown-xml, json |
| `--embed-source` | `-e` | Embed source document in output |

### Compression Options

| Option | Description |
|--------|-------------|
| `--compressor` | Enable/disable: on, off |
| `--compressor-mode` | Engine: exact, agent (default: exact) |
| `--compressor-source-scope` | Source handling: off, per-source, merged |

### Resource Limits

| Option | Description |
|--------|-------------|
| `--max-size` | Maximum file size in bytes |
| `--timeout` | Command timeout in seconds |

### Informational

| Option | Description |
|--------|-------------|
| `--list` | List available context presets |
| `--inspect-config` | Show merged configuration without loading |
| `--version` | Show version |

### Global Options

| Flag | Description |
|------|-------------|
| `-q`, `--quiet` | Suppress non-essential output |
| `-v`, `--verbose` | Show verbose output |
| `-d`, `--debug` | Show debug output |
| `--help` | Show help |

## Load a task for an assignment

Run `ace-bundle task://8pp.t.q7w --output stdio` with `ace-support-nav` 0.28.9 or later and `ace-task` 0.42.0 or later. Install `ace-task` alongside `ace-bundle` for this protocol. A direct task load retains the specification, including its frontmatter, and expands its declared presets, files, sections and commands. The specification stays uncompressed. JSON, YAML and XML output group nested inputs under files and commands. Only load trusted ordinary tasks because their commands run locally. A missing input, unsuccessful command or ambiguous reference fails the load. Correct the named input before continuing.

A protected worker receives its prepared text verbatim. It cannot fall back to the ordinary resolver. Review-safe loads forbid command protocols. The assignment handles prerequisite tasks and prior reports separately.

## Examples

```bash
# Load project context (default preset)
ace-bundle project

# Lightweight onboarding context
ace-bundle project-base

# List available presets
ace-bundle --list

# Load workflow instruction via protocol
ace-bundle wfi://task/plan

# Load guide via protocol
ace-bundle guide://workflow-context-embedding

# Merge multiple presets
ace-bundle -p base -p development

# Load from file
ace-bundle -f path/to/custom.yml

# Print to stdout instead of caching
ace-bundle project --output stdio

# Inspect resolved configuration without loading
ace-bundle project --inspect-config

# Enable compression
ace-bundle project --compressor on --compressor-mode exact
```

## Common Commands

| Command | What it does |
|---------|-------------|
| `ace-bundle project` | Load full project context |
| `ace-bundle project-base` | Load lightweight onboarding context |
| `ace-bundle --list` | List available presets |
| `ace-bundle wfi://task/plan` | Load workflow via protocol |
| `ace-bundle -p base -p custom` | Merge multiple presets |
| `ace-bundle --inspect-config` | Show resolved config |

## Runtime Help

```bash
ace-bundle --help
```
