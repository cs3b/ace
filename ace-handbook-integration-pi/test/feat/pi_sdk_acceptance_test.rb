# frozen_string_literal: true

require "open3"
require "ace/wake"
require_relative "../test_helper"

# Candidate projection and real Pi SDK acceptance with an offline scripted provider.
# This exercises the package payload and CLI boundary without a live Lab agent
# or paid model. Installed release acceptance remains a separate deployment gate.
class Ace::Handbook::Integration::PiSdkAcceptanceTest < Minitest::Test
  def test_extension_artifact_wakes_agents_through_real_pi_runtime
    skip "node is not installed" unless node_bin
    pi_root = pi_package_root
    skip "pi-coding-agent package not found (install the pi CLI)" unless pi_root
    assert File.file?(extension_entry),
      "the candidate ace-wake entrypoint is missing at #{extension_entry}"

    Dir.mktmpdir do |tmpdir|
      project_root = File.join(tmpdir, "project")
      FileUtils.mkdir_p(project_root)
      FileUtils.cp_r(package_root, File.join(project_root, "ace-handbook-integration-pi"))
      # The manifest's extensions_package (ace-wake) must be present as a
      # sibling package — the standard monorepo layout the projection
      # resolves first.
      FileUtils.cp_r(ace_wake_package_root, File.join(project_root, "ace-wake"))

      syncer = Ace::Handbook::Organisms::ProviderSyncer.new(
        project_root: project_root,
        prompt_inventory: Ace::Handbook::Organisms::PromptTemplateInventory.new(project_root: project_root, gem_roots: []),
        config: {}
      )
      result = syncer.sync(provider: "pi").first
      # Current packaging truth: the pi manifest declares extensions_dir
      # .pi/extensions + extensions_package ace-wake, so pi sync projects
      # the published extension assets into the throwaway project.
      assert_equal ".pi/extensions", result.fetch(:relative_extensions_dir)
      assert File.file?(File.join(project_root, ".pi", "extensions", "ace-wake", "index.js")),
        "pi sync must project the ace-wake entrypoint into .pi/extensions"

      stdout, stderr, status = Open3.capture3(
        { "PI_PKG_ROOT" => pi_root, "EXT_PATH" => extension_entry,
          "ACE_WATCH_EXECUTABLE" => File.join(ace_wake_package_root, "exe/ace-watch") },
        node_bin, "--test", acceptance_target
      )
      assert status.success?, "ace-wake acceptance failed:\n#{stdout}\n#{stderr}"
      assert_match(/^ℹ fail 0$/m, stdout)
    end
  end

  private

  def package_root
    File.expand_path("../..", __dir__)
  end

  def extension_entry
    File.join(ace_wake_package_root, "handbook/extensions/ace-wake/index.js")
  end

  def ace_wake_package_root
    # Test the candidate sibling package, independently of the operational runtime.
    File.expand_path("../../../ace-wake", __dir__)
  end

  def acceptance_target
    File.expand_path("../../../ace-wake/test/acceptance/pi-sdk-acceptance.test.mjs", __dir__)
  end

  def node_bin
    candidate = ENV.fetch("NODE_BIN", "node")
    paths = candidate.include?(File::SEPARATOR) ? [candidate] : ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { |dir| File.join(dir, candidate) }
    paths.find { |path| File.file?(path) && File.executable?(path) }
  end

  def pi_package_root
    candidates = [ENV["PI_PKG_ROOT"]].compact
    npm_root = IO.popen(["npm", "root", "-g"], &:read).to_s.strip
    candidates << File.join(npm_root, "@earendil-works", "pi-coding-agent") unless npm_root.empty?

    which_pi = IO.popen(["which", "pi"], &:read).to_s.strip
    if !which_pi.empty? && File.symlink?(which_pi)
      resolved = (File.realpath(which_pi) rescue which_pi)
      if resolved.include?("pi-coding-agent")
        candidates << File.expand_path("../..", File.dirname(resolved))
      end
    end

    candidates.find { |dir| File.file?(File.join(dir, "package.json")) }
  end
end
