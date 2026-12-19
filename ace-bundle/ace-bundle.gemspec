# frozen_string_literal: true

require_relative "lib/ace/bundle/version"

Gem::Specification.new do |spec|
  spec.name = "ace-bundle"
  spec.version = Ace::Bundle::VERSION
  spec.authors = ["Michal Czyz"]
  spec.email = ["mc@cs3b.com"]

  spec.summary = "Assemble multiple sources into a single bundled file, with optional compression"
  spec.description = "Assembles files, shell commands, and git diffs into a single bundled file. " \
                     "Configured via presets or markdown frontmatter with protocol URL support " \
                     "(wfi://, guide://, tmpl://, prompt://, task://). Output to stdout or cache, " \
                     "with optional compression through ace-compressor."
  spec.homepage = "https://github.com/cs3b/ace"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2.0"

  # RubyGems defaults unset gemspec dates to 1980-01-02, so set an explicit release date.
  # rubocop:disable Gemspec/DeprecatedAttributeAssignment
  spec.date = Time.now.utc.strftime("%Y-%m-%d")
  # rubocop:enable Gemspec/DeprecatedAttributeAssignment

  spec.metadata["allowed_push_host"] = "https://rubygems.org"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/cs3b/ace/tree/main/ace-bundle/"
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/ace-bundle/CHANGELOG.md"

  # Specify which files should be added to the gem when it is released.
  spec.files = Dir.glob(%w[
    migrations/*.md
    lib/**/*
    handbook/**/*
    exe/*
    .ace-defaults/**/*
    *.md
    LICENSE
    Rakefile
  ]).select { |f| File.file?(f) }

  spec.bindir = "exe"
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]

  # Runtime dependencies
  spec.add_dependency "ace-support-cli", "~> 0.6"
  spec.add_dependency "ace-support-config", "~> 0.18"
  spec.add_dependency "ace-support-core", "~> 0.32" # For FileAggregator, OutputFormatter, etc.
  spec.add_dependency "ace-support-fs", "~> 0.3" # For ProjectRootFinder
  # ace-git: Centralized Git/GitHub operations (diffs, PR metadata, branch info)
  # Replaces internal GitExtractor, PrIdentifierParser, GhPrExecutor (removed in v0.20.0)
  spec.add_dependency "ace-git", "~> 0.24"
  spec.add_dependency "ace-git-github", "~> 0.2" # PR bundle diffs via the GitHub provider
  spec.add_dependency "ace-support-nav", "~> 0.28", ">= 0.28.9" # Includes the packaged task:// protocol.
  spec.add_dependency "ace-runtime", "~> 0.3" # Held installed task-context entry selection
  spec.add_dependency "ace-herdr", "~> 0.6" # Maintained bounded fixed CLI process boundary
  spec.add_dependency "ace-compressor", "~> 0.25" # For --compress option (section content compression)

  # Development dependencies managed in root Gemfile
end
