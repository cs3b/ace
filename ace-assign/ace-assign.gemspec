# frozen_string_literal: true

require_relative "lib/ace/assign/version"

Gem::Specification.new do |spec|
  spec.name = "ace-assign"
  spec.version = Ace::Assign::VERSION
  spec.authors = ["Michal Czyz"]
  spec.email = ["mc@cs3b.com"]

  spec.summary = "Multi-step assignment execution with nesting, fork delegation, and inspectable traces"
  spec.description = "Turns work into multi-step assignments with nested substeps, fork delegation to long-running agent subprocesses, and inspectable session traces. Steps are defined from a catalog, assembled via presets, and driven through a restartable queue."
  spec.homepage = "https://github.com/cs3b/ace"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2.0"

  # RubyGems defaults unset gemspec dates to 1980-01-02, so set an explicit release date.
  # rubocop:disable Gemspec/DeprecatedAttributeAssignment
  spec.date = Time.now.utc.strftime("%Y-%m-%d")
  # rubocop:enable Gemspec/DeprecatedAttributeAssignment

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "#{spec.homepage}/tree/main/ace-assign/"
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/ace-assign/CHANGELOG.md"

  # Specify which files should be added to the gem when it is released.
  spec.files = Dir.glob(%w[
    migrations/*.md
    lib/**/*
    exe/*
    docs/**/*
    handbook/**/*
    .ace-defaults/**/*
    *.md
    LICENSE
    Rakefile
  ]).select { |f| File.file?(f) }
  spec.bindir = "exe"
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]

  # Dependencies
  spec.add_dependency "ace-llm-providers-cli", "~> 0.36.1", ">= 0.36.3"
  spec.add_dependency "ace-support-fs", "~> 0.3"
  # Shipped presets/catalog steps execute these CLIs, so they stay runtime
  # dependencies even though this package never requires their libraries.
  spec.add_dependency "ace-git", "~> 0.30"
  spec.add_dependency "json", ">= 2.20", "< 3"
  spec.add_dependency "ace-support-cli", "~> 0.6", ">= 0.6.10"
  spec.add_dependency "ace-support-core", "~> 0.31"
  spec.add_dependency "ace-support-config", "~> 0.18", ">= 0.18.4"
  spec.add_dependency "ace-support-nav", "~> 0.28", ">= 0.28.8"
  spec.add_dependency "ace-b36ts", "~> 0.14"
  spec.add_dependency "ace-llm", "~> 0.39"
  spec.add_dependency "ace-review", "~> 0.62.0"
  spec.add_dependency "ace-task", "~> 0.40", ">= 0.43.0"
  spec.add_dependency "ace-bundle", "~> 0.47.0"
  # ace-runtime resolves terminal adapters through its lazy
  # `ace/runtime/adapters/<name>` entrypoints, so the fork launcher still needs
  # the tmux and Herdr adapter gems even though this package never references
  # their constants directly.
  spec.add_dependency "ace-runtime", "~> 0.3"
  spec.add_dependency "ace-tmux", "~> 0.18"
  spec.add_dependency "ace-herdr", "~> 0.6", ">= 0.8.1"

  # Development dependencies
  spec.add_development_dependency "ace-support-test-helpers", "~> 0.14"
  spec.add_development_dependency "minitest", "~> 5.0"
  spec.add_development_dependency "rake", "~> 13.0"
end
