# frozen_string_literal: true

require_relative "test_helper"
require "ace/wake"

# Import hygiene for the published extension (guard restored after it was
# dropped in d8b239437): the extension loads inside the Pi SDK runtime
# with no bundled node_modules, so every shipped JavaScript file may only
# import relative modules and node builtins — a bare npm import would
# break the deployed extension at load time.
class ExtensionImportsTest < Minitest::Test
  IMPORT_PATTERN = /^\s*import\s+[^"']*["']([^"']+)["']|^\s*import\s+["']([^"']+)["']|^\s*export\s+(?:\*|\{[^}]*\})\s+from\s+["']([^"']+)["']/.freeze

  def test_installable_gem_contains_the_cli_and_shared_runtime_with_readiness_owner
    root = File.expand_path("..", __dir__)
    spec = Dir.chdir(root) { Gem::Specification.load(File.join(root, "ace-wake.gemspec")) }
    assert_includes spec.executables, "ace-watch"
    %w[exe/ace-watch lib/ace/wake/cli.rb lib/ace/wake/actor_store.rb
      libexec/ace-watch/command.js libexec/ace-watch/runner.js
      libexec/ace-watch/package.json libexec/ace-watch/wake/eyes.js
      handbook/extensions/ace-wake/index.js].each do |path|
      assert_includes spec.files, path, "missing installed payload: #{path}"
    end
    owner = spec.runtime_dependencies.find { |dependency| dependency.name == "ace-overseer" }
    refute_nil owner
    refute owner.match?("ace-overseer", "0.31.4"), "old session-only readiness cannot verify the new actor owner"
    assert owner.match?("ace-overseer", "0.31.5")
  end

  def test_shipped_javascript_imports_only_relative_modules_and_node_builtins
    files = [Ace::Wake.extension_root, Ace::Wake.runtime_root].flat_map do |root|
      Dir.glob(File.join(root, "**", "*.js"))
    end.sort
    refute_empty files, "extension sources not found under #{Ace::Wake.extension_root}"

    offenders = files.flat_map do |file|
      imports = File.read(file).scan(IMPORT_PATTERN).flatten.compact.uniq
      imports.reject { |name| name.start_with?(".", "node:") }
        .map { |name| "#{file.sub("#{Ace::Wake.extension_root}/", "")}: #{name}" }
    end

    assert_empty offenders,
      "the extension must rely only on relative modules and node builtins:\n#{offenders.join("\n")}"
  end
end
