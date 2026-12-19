# frozen_string_literal: true

require_relative "lib/ace/git/worktree/version"

Gem::Specification.new do |spec|
  spec.name = "ace-git-worktree"
  spec.version = Ace::Git::Worktree::VERSION
  spec.authors = ["Michal Czyz"]
  spec.email = ["mc@cs3b.com"]

  spec.summary = "Task-aware git worktree management with isolated environments in one command"
  spec.description = <<~DESC
    ace-git-worktree creates isolated worktrees for tasks, pull requests, and
    branches, with task metadata updates, configurable hooks, and cleanup
    workflows for focused development.
  DESC
  spec.homepage = "https://github.com/cs3b/ace"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2.0"

  # RubyGems defaults unset gemspec dates to 1980-01-02, so set an explicit release date.
  # rubocop:disable Gemspec/DeprecatedAttributeAssignment
  spec.date = Time.now.utc.strftime("%Y-%m-%d")
  # rubocop:enable Gemspec/DeprecatedAttributeAssignment

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "#{spec.homepage}/tree/main/ace-git-worktree/"
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/ace-git-worktree/CHANGELOG.md"

  # Specify which files should be added to the gem when it is released.
  spec.files = Dir.glob(%w[
    migrations/*.md
    lib/**/*
    handbook/**/*
    docs/**/*
    exe/*
    .ace-defaults/**/*
    *.md
    LICENSE
    Rakefile
  ]).select { |f| File.file?(f) }

  spec.bindir = "exe"
  spec.executables = ["ace-git-worktree"]
  spec.require_paths = ["lib"]

  # Runtime dependencies
  spec.add_dependency "ace-support-cli", "~> 0.6"
  spec.add_dependency "ace-support-core", "~> 0.31"
  spec.add_dependency "ace-support-config", "~> 0.18"
  spec.add_dependency "ace-git", "~> 0.29"
  spec.add_dependency "ace-task", "~> 0.37"
  spec.add_dependency "ace-runtime", "~> 0.1"
  spec.add_dependency "ace-tmux", "~> 0.18"
  spec.add_dependency "ace-herdr", "~> 0.4"

  # Development dependencies are managed in the root Gemfile
  spec.add_development_dependency "rake"
  spec.add_development_dependency "minitest"
  spec.add_development_dependency "ace-support-test-helpers", "~> 0.14"
end
