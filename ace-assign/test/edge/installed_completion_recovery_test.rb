# frozen_string_literal: true

require_relative "../test_helper"
require "open3"
require "tmpdir"

# Set ACE_INSTALLED_HOME in the runner's fixture overrides to an isolated
# installation of the built gem and its runtime dependencies.
class InstalledCompletionRecoveryTest < AceAssignTestCase
  def test_reconciles_one_interrupted_effect_across_fresh_processes
    skip "requires explicit ACE_INSTALLED_HOME fixture override" unless ENV["ACE_INSTALLED_HOME"]

    gems = File.realpath(ENV.fetch("ACE_INSTALLED_HOME"))
    Dir.mktmpdir("ace-completion") do |dir|
      @repo = File.join(dir, "project")
      home = File.join(dir, "home")
      FileUtils.mkdir_p([home, @repo])
      @cli = File.join(gems, "bin", "ace-assign")
      assert File.realpath(@cli).start_with?("#{gems}/")
      @env = {"ACE_TOOLCHAIN" => "installed", "HOME" => home, "GEM_HOME" => gems, "GEM_PATH" => gems,
              "PATH" => "#{gems}/bin:#{File.dirname(RbConfig.ruby)}:/usr/bin:/bin"}
      assert system(@env, "git", "init", "-q", chdir: @repo, unsetenv_others: true)
      FileUtils.mkdir_p(File.join(@repo, "jobs"))
      File.write(File.join(@repo, "jobs", "job.yml"), <<~YAML)
        assignment:
          name: isolated-recovery
        steps:
          - name: create
            instructions: Record one observed effect.
          - name: check
            instructions: Must stay pending.
      YAML
      invoke("create", "--yaml", "jobs/job.yml")
      id = JSON.parse(invoke("status", "--format", "json")).fetch("assignment").fetch("id")
      target = ["--assignment", id]
      invoke("start", "010", *target)
      root = File.join(@repo, ".ace-local", "assign", id)
      step = File.join(root, "steps", "010-create.st.md")
      report = File.join(root, "reports", "010-create.r.md")
      active = File.read(step)
      finish = ["finish", "010", "--message", "Verified object 42", *target]
      invoke(*finish)
      # Reconstruct the exact boundary between the two independent renames.
      File.write(step, active)
      bytes = File.read(report)
      interrupted = JSON.parse(invoke("status", "--format", "json", *target))
      assert_includes invoke("step", *target, success: false), "Interrupted completion"
      assert_equal ["010"], interrupted["interrupted_steps"]
      assert_equal "stalled", interrupted.dig("assignment", "state")
      refute interrupted.dig("assignment", "recovery")
      2.times do
        invoke(*finish)
        state = JSON.parse(invoke("status", "--format", "json", *target))
        assert_equal id, state.dig("assignment", "id")
        assert_equal %w[done pending], state.fetch("steps").map { |entry| entry["status"] }
        assert_equal [report], Dir.glob(File.join(root, "reports", "*.r.md"))
        assert_equal bytes, File.read(report)
      end
      File.delete(report)
      assert_includes invoke("status", *target, success: false), "missing completion report"
      invoke("create", "--yaml", "jobs/job.yml")
      assert_includes invoke("status"), "unreadable: #{id}"
      rows = JSON.parse(invoke("list", "--format", "json"))
      assert_equal 2, rows.size
      assert_equal "paused", rows.find { |row| row["id"] != id }["state"]
      damaged = rows.find { |row| row["id"] == id }
      assert_equal "stalled", damaged["state"]
      assert_includes damaged["read_error"], "missing completion report"
    end
  end

  private

  def invoke(*args, success: true)
    out, err, status = Open3.capture3(@env, @cli, *args, chdir: @repo, unsetenv_others: true)
    assert_equal success, status.success?, "#{args.inspect}\n#{out}\n#{err}"
    success ? out : "#{out}#{err}"
  end
end
