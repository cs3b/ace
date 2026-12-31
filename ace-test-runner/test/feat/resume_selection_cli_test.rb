# frozen_string_literal: true

require_relative "../test_helper"
require "open3"
require "tmpdir"
require "timeout"
require "yaml"

class ResumeSelectionCliTest < Minitest::Test
  ROOT = File.expand_path("../../..", __dir__)
  RUNNER = File.join(ROOT, "bin/ace-test")

  def with_repository
    Dir.mktmpdir("ace-resume-selection-") do |root|
      FileUtils.mkdir_p(File.join(root, ".ace/test"))
      FileUtils.mkdir_p(File.join(root, "signals"))
      File.write(File.join(root, ".gitignore"), "/signals/\n.ace-local/\n.bundle/\nGemfile.lock\n")
      packages = %w[alpha beta gamma].each_with_index.map do |name, index|
        package = File.join(root, name)
        FileUtils.mkdir_p(File.join(package, "test/fast"))
        File.write(File.join(package, "Gemfile"), "eval_gemfile #{File.join(ROOT, 'Gemfile').inspect}\n")
        configure_fixture_bundle(package)
        File.write(File.join(package, "#{name}.gemspec"),
          "Gem::Specification.new do |s|\n#{'s.add_dependency "gamma"' if name == 'alpha'}\nend\n")
        File.write(File.join(package, "input.rb"), "# #{name}\n")
        File.write(File.join(package, "test/fast/probe_test.rb"), probe(root, name))
        {"name" => name, "path" => name, "priority" => index + 1}
      end
      File.write(File.join(root, ".ace/test/suite.yml"), YAML.dump(
        {"test_suite" => {"max_parallel" => 1, "packages" => packages}}))
      git(root, "init", "--quiet")
      git(root, "add", ".")
      git(root, "-c", "user.name=ACE Fixture", "-c", "user.email=ace-fixture@example.invalid",
        "commit", "--no-gpg-sign", "--quiet", "-m", "baseline")
      yield root
    end
  end

  def probe(root, name)
    <<~RUBY
      require "minitest/autorun"
      class #{name.capitalize}ResumeProbe < Minitest::Test
        def test_marker
          File.open(#{File.join(root, 'signals/trace').inspect}, "a") { |file| file.puts #{name.inspect} }
          abort_now = File.file?(#{File.join(root, "signals/fail-#{name}").inspect})
          sleep(0.01) until File.exist?(#{File.join(root, "signals/release-#{name}").inspect}) if #{name == "beta"}
          assert !abort_now
        end
      end
    RUBY
  end

  def git(root, *args)
    _stdout, stderr, status = Open3.capture3("git", "-C", root, *args)
    assert status.success?, stderr
  end

  def cli(root, *args)
    stdout, stderr, status = Open3.capture3(RbConfig.ruby, RUNNER, *args, chdir: root)
    [stdout + stderr, status.exitstatus]
  end

  def read_run(root, execution_id = nil)
    reports = Dir.glob(File.join(root, ".ace-local/test/reports/suite/*/summary.json"))
    reports = reports.select { |file| File.basename(File.dirname(file)) == execution_id } if execution_id
    reports.max_by { |file| File.mtime(file) }.then { |path| JSON.parse(File.read(path)) }
  end

  def trace(root)
    path = File.join(root, "signals/trace")
    File.file?(path) ? File.readlines(path, chomp: true) : []
  end

  def interrupt_in_beta(root)
    Open3.popen3(RbConfig.ruby, RUNNER, chdir: root, pgroup: true) do |stdin, stdout, stderr, waiter|
      stdin.close
      Timeout.timeout(25) { sleep(0.02) until trace(root).include?("beta") }
      Process.kill("INT", waiter.pid)
      output = stdout.read + stderr.read
      assert_equal 130, waiter.value.exitstatus, output
      assert_includes output, "INTERRUPTED"
    ensure
      Process.kill("TERM", -waiter.pid) if waiter.alive?
    end
  end

  def test_resume_reuses_only_complete_compatible_groups
    with_repository do |root|
      interrupt_in_beta(root)
      assert_equal %w[alpha beta], trace(root)
      interrupted = read_run(root)
      assert_equal 130, interrupted.fetch("exit_code")
      assert_equal [true, false, false], interrupted.fetch("results").map { |entry| entry.fetch("success") }
      source = interrupted.fetch("execution_id")

      File.write(File.join(root, "signals/release-beta"), "")
      File.unlink(File.join(root, "signals/trace"))
      output, code = cli(root, "--resume", source)
      assert_equal 0, code, output
      assert_equal %w[beta gamma], trace(root).sort
      resumed = read_run(root)
      assert_equal 1, resumed.fetch("reused_tests")
      assert_equal 2, resumed.fetch("fresh_tests")
      assert_equal source, resumed.dig("lineage", "run")

      File.unlink(File.join(root, "signals/trace"))
      output, code = cli(root, "--resume", resumed.fetch("execution_id"))
      assert_equal 0, code, output
      assert_empty trace(root)
      converged = read_run(root)
      assert_equal 3, converged.fetch("reused_tests")
      assert_equal 0, converged.fetch("fresh_tests")

      File.write(File.join(root, "gamma/input.rb"), "# changed dependency\n")
      output, code = cli(root, "--resume", source)
      assert_equal 0, code, output
      assert_equal %w[alpha beta gamma], trace(root).sort
    end
  end

  def test_scoped_run_can_resume_without_widening_to_the_repository
    with_repository do |root|
      output, code = cli(root, "--package", "alpha")
      assert_equal 0, code, output
      report = Dir.glob(File.join(root, ".ace-local/test/reports/alpha/*/summary.json"))
        .reject { |path| File.dirname(path).end_with?("/latest") }.fetch(0)
      source = JSON.parse(File.read(report)).fetch("execution_id")
      File.unlink(File.join(root, "signals/trace"))

      output, code = cli(root, "--resume", source)
      assert_equal 0, code, output
      assert_empty trace(root)
      assert_equal 1, read_run(root).fetch("reused_tests")
    end
  end

  def with_script_package(exit_code: 0)
    Dir.mktmpdir("ace-resume-script") do |root|
      FileUtils.mkdir_p(File.join(root, ".ace/test-runner"))
      FileUtils.mkdir_p(File.join(root, ".ace-local"))
      File.write(File.join(root, ".gitignore"), ".ace-local/\n.bundle/\nGemfile.lock\n")
      File.write(File.join(root, "Gemfile"), "eval_gemfile #{File.join(ROOT, 'Gemfile').inspect}\n")
      configure_fixture_bundle(root)
      File.write(File.join(root, "package.json"), JSON.generate(name: "editor", type: "module"))
      File.write(File.join(root, ".ace/test-runner/config.yml"), <<~YAML)
        version: 1
        javascript:
          packages:
            editor:
              root: "."
              targets:
                fast:
                  - engine: script
                    operation: assets
                    script: check-assets.mjs
      YAML
      File.write(File.join(root, "check-assets.mjs"), <<~JS)
        import { appendFileSync } from "node:fs"
        appendFileSync(".ace-local/calls", "x")
        console.log("4727/4727 passed")
        process.exitCode = #{exit_code}
      JS
      git(root, "init", "--quiet")
      git(root, "add", ".")
      git(root, "-c", "user.name=ACE Fixture", "-c", "user.email=ace-fixture@example.invalid",
        "commit", "--no-gpg-sign", "--quiet", "-m", "script fixture")

      yield root
    end
  end

  def test_script_failure_refusal_points_to_the_scoped_card_without_another_execution
    with_script_package(exit_code: 1) do |root|
      output, code = cli(root, "--package", "editor")
      assert_equal 1, code, output
      path = Dir.glob(File.join(root, ".ace-local/test/reports/editor/*/issues/F01.md"))
        .reject { |file| file.include?("/latest/") }.fetch(0)
      source = File.basename(File.dirname(File.dirname(path)))
      output, code = cli(root, "--failed", source, "--issue", "F01")
      assert_equal 2, code, output
      assert_includes output, File.realpath(path)
      assert_includes File.read(path), "ace-test --package editor fast"
      File.unlink(path)
      File.symlink(File.join(root, "package.json"), path)
      index = File.realpath(File.join(File.dirname(path), "..", "issues.json"))
      [[], ["--issue", "F01"]].each do |selector|
        output, code = cli(root, "--failed", source, *selector)
        assert_equal 2, code, output
        assert_includes output, index
        refute_includes output, "F01.md"
      end
      assert_equal "x", File.read(File.join(root, ".ace-local/calls"))
    end
  end

  def test_resuming_one_script_package_preserves_the_operation_without_creating_tests
    with_script_package do |root|
      %w[one two].each do |name|
        Dir.mkdir(File.join(root, name))
        File.write(File.join(root, name, "asset"), "same")
      end
      link = File.join(root, "assets")
      File.symlink("one", link)
      git(root, "add", "one", "two", "assets")
      output, code = cli(root, "--package", "editor")
      assert_equal 0, code, output
      assert_includes output, "1 operation"
      refute_includes output, "4727/4727"
      path = Dir.glob(File.join(root, ".ace-local/test/reports/editor/*/summary.json"))
        .reject { |file| File.dirname(file).end_with?("/latest") }.fetch(0)
      source = JSON.parse(File.read(path)).fetch("execution_id")
      output, code = cli(root, "--resume", source)
      assert_equal 0, code, output
      assert_equal "x", File.read(File.join(root, ".ace-local/calls"))
      assert_includes output, "1 operation (0 fresh, 1 reused)"
      assert_equal [0, 1, 0], read_run(root).values_at("total_tests", "operations", "operation_failures")

      File.unlink(link)
      File.symlink("two", link)
      output, code = cli(root, "--resume", source)
      assert_equal 0, code, output
      assert_equal "xx", File.read(File.join(root, ".ace-local/calls"))
      assert_includes output, "1 operation (1 fresh, 0 reused)"
    end
  end

  def test_later_failure_with_same_inputs_invalidates_old_success
    with_repository do |root|
      File.write(File.join(root, "signals/release-beta"), "")
      output, code = cli(root)
      assert_equal 0, code, output
      original = read_run(root).fetch("execution_id")
      failure = File.join(root, "signals/fail-beta")
      File.write(failure, "")
      output, code = cli(root)
      assert_equal 1, code, output
      File.unlink(failure)
      File.unlink(File.join(root, "signals/trace"))

      output, code = cli(root, "--resume", original)
      assert_equal 0, code, output
      assert_equal ["beta"], trace(root)
      assert_equal 2, read_run(root).fetch("reused_tests")
    end
  end
end
