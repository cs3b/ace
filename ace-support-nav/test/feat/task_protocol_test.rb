# frozen_string_literal: true

require "test_helper"
require "ace/support/nav/cli"
require "ace/support/cli"
require "tempfile"

class TaskProtocolIntegrationTest < Minitest::Test
  private def run_cli(args)
    Ace::Support::Cli::Runner.new(Ace::Support::Nav::CLI).call(args: args)
  end

  def setup
    @temp_dir = create_temp_ace_directory
    @home = ENV["HOME"]
    ENV["HOME"] = File.join(@temp_dir, "home")
    FileUtils.mkdir_p(ENV["HOME"])
    setup_task_protocol_config
    @original_dir = Dir.pwd
    Dir.chdir(@temp_dir)
  end

  def teardown
    ENV["HOME"] = @home
    Dir.chdir(@original_dir)
    cleanup_temp_directory(@temp_dir)
  end

  def setup_task_protocol_config
    # Create task:// protocol configuration
    protocols_dir = File.join(@temp_dir, ".ace", "nav", "protocols")
    FileUtils.mkdir_p(protocols_dir)

    protocol_config = {
      "protocol" => "task",
      "type" => "cmd",
      "name" => "Task Navigation",
      "description" => "Navigate to tasks via ace-task delegation",
      "enabled" => true,
      "command_template" => "echo task %{ref}",  # Use echo for testing
      "pass_through_options" => ["--path", "--content", "--tree"]
    }

    File.write(
      File.join(protocols_dir, "task.yml"),
      protocol_config.to_yaml
    )
  end

  def test_packaged_task_protocol_and_project_precedence
    loader = Ace::Support::Nav::Molecules::ConfigLoader.new
    assert_equal "echo task %{ref}", loader.load_protocol_config("task")["command_template"]
    File.unlink(File.join(@temp_dir, ".ace", "nav", "protocols", "task.yml"))
    loader = Ace::Support::Nav::Molecules::ConfigLoader.new
    assert_equal "ace-task show %{ref} --path --require-unique", loader.load_protocol_config("task")["command_template"]
  end

  def test_delegate_and_capture_share_selected_executable_and_child_environment
    File.unlink(".ace/nav/protocols/task.yml")
    launcher = File.join(@temp_dir, "selected")
    File.write(launcher, <<~SH)
      #!/bin/sh
      test "$SELECTED" = "yes" || exit 23
      test "$#" -eq 4 || exit 24
      echo "$@" > arguments
      echo "task.s.md"
    SH
    File.chmod(0o755, launcher)
    toolchain = Ace::Support::Cli::Toolchain
    toolchain.stub(:installed?, true) do
      select_command = lambda do |name|
        assert_equal "ace-task", name
        launcher
      end
      toolchain.stub(:executable, select_command) do
        toolchain.stub(:child_environment, {"SELECTED" => "yes"}) do
          assert_equal 0, Ace::Support::Nav::Organisms::CommandDelegator.new.delegate("task://083")
          assert_equal "show 083 --path --require-unique", File.read("arguments").strip
          engine = Ace::Support::Nav::Organisms::NavigationEngine.new
          assert_equal "task.s.md", engine.resolve_cmd_to_path("task://084")
          assert_equal "show 084 --path --require-unique", File.read("arguments").strip
          _, error = capture_io { assert_nil engine.resolve_cmd_to_path("task://083 --root other") }
          assert_includes error, "Invalid task reference"
          assert_equal "show 084 --path --require-unique", File.read("arguments").strip
        end
      end
    end
  end

  def test_auto_mode_prefers_bundle_binstub_then_explicit_bundler_setup
    previous = ENV["BUNDLE_GEMFILE"]
    ENV["BUNDLE_GEMFILE"] = File.join(@temp_dir, "Gemfile")
    File.unlink(".ace/nav/protocols/task.yml")
    FileUtils.mkdir_p("bin")
    File.write("bin/ace-task", "#!/bin/sh\necho project-task\n")
    File.chmod(0o755, "bin/ace-task")
    delegator = Ace::Support::Nav::Organisms::CommandDelegator.new
    assert_equal "project-task", delegator.capture_path("task://083")
    File.unlink("bin/ace-task")
    Gem.stub(:bin_path, "/bundle/ace-task") do
      args = delegator.send(:invocation, %w[ace-task show 083])
      assert_equal [{}, Gem.ruby, "-rbundler/setup", "/bundle/ace-task", "show", "083"], args
    end
  ensure
    ENV["BUNDLE_GEMFILE"] = previous
  end

  def test_packaged_protocol_diagnoses_malformed_refs_and_unsupported_options
    File.unlink(".ace/nav/protocols/task.yml")
    error = assert_raises(Ace::Support::Cli::Error) { run_cli(["resolve", "task://-x"]) }
    assert_includes error.message, "Invalid task reference"
    %w[--tree --content].each do |flag|
      error = assert_raises(Ace::Support::Cli::Error) { run_cli(["resolve", "task://083", flag]) }
      assert_includes error.message, "ace-task show 083 #{flag}"
    end
  end

  def test_timed_out_capture_reaps_the_selected_child
    config = {"protocol" => "task", "type" => "cmd", "command_template" => "sleep 5"}
    File.write(".ace/nav/protocols/task.yml", config.to_yaml)
    delegator = Ace::Support::Nav::Organisms::CommandDelegator.new
    terminator = Ace::Core::Atoms::ProcessTerminator
    terminate = terminator.method(:terminate)
    group = nil
    stop = lambda do |pid|
      group = pid
      terminate.call(pid)
    end
    terminator.stub(:terminate, stop) do
      _, error = capture_io { assert_nil delegator.capture_path("task://083", timeout: 0.1) }
      assert_includes error, "timed out"
    end
    assert_operator group, :<, 0
    assert_raises(Errno::ESRCH) { Process.kill(0, -group) }
  end

  def test_resolver_rejects_failed_delegation
    File.write(".ace/nav/protocols/task.yml", {"protocol" => "task", "type" => "cmd", "command_template" => "false"}.to_yaml)
    assert_raises(Ace::Support::Cli::Error) { run_cli(["resolve", "task://083"]) }
  end

  def test_task_protocol_detected_as_cmd_type
    config_loader = Ace::Support::Nav::Molecules::ConfigLoader.new(
      File.join(@temp_dir, ".ace", "nav")
    )

    assert_equal "cmd", config_loader.protocol_type("task")
  end

  def test_task_protocol_delegation_with_simple_reference
    # Test that delegation succeeds (no exception = exit code 0)
    # Per ADR-023, success is represented by no exception raised
    capture_io do
      run_cli(["resolve", "task://083"])
    end
    # No exception raised = success
  end

  def test_task_protocol_delegation_with_full_reference
    capture_io do
      run_cli(["resolve", "task://v.0.9.0+task.083"])
    end
    # No exception raised = success
  end

  def test_task_protocol_with_path_option
    capture_io do
      run_cli(["resolve", "task://083", "--path"])
    end
    # No exception raised = success
  end

  def test_task_protocol_with_content_option
    capture_io do
      run_cli(["resolve", "task://083", "--content"])
    end
    # No exception raised = success
  end

  def test_task_protocol_with_tree_option
    capture_io do
      run_cli(["resolve", "task://083", "--tree"])
    end
    # No exception raised = success
  end

  def test_task_protocol_with_backlog_reference
    capture_io do
      run_cli(["resolve", "task://backlog+025"])
    end
    # No exception raised = success
  end

  def test_task_protocol_with_prefixed_reference
    capture_io do
      run_cli(["resolve", "task://task.083"])
    end
    # No exception raised = success
  end

  def test_cmd_protocol_check_in_navigation_engine
    engine = Ace::Support::Nav::Organisms::NavigationEngine.new

    # Need to setup config in engine's context
    Dir.chdir(@temp_dir) do
      assert engine.cmd_protocol?("task")
      refute engine.cmd_protocol?("wfi")  # wfi is file-based
    end
  end

  def test_resolve_cmd_to_path_returns_captured_output
    Tempfile.create("task_test") do |f|
      # Write content so the file exists on disk
      f.write("task file content")
      f.flush

      # Update the protocol config to echo the temp file path
      protocols_dir = File.join(@temp_dir, ".ace", "nav", "protocols")
      protocol_config = {
        "protocol" => "task",
        "type" => "cmd",
        "name" => "Task Navigation",
        "description" => "Navigate to tasks via ace-task delegation",
        "enabled" => true,
        "command_template" => "echo #{f.path}",
        "pass_through_options" => ["--path", "--content", "--tree"]
      }
      File.write(File.join(protocols_dir, "task.yml"), protocol_config.to_yaml)

      Dir.chdir(@temp_dir) do
        engine = Ace::Support::Nav::Organisms::NavigationEngine.new
        result = engine.resolve_cmd_to_path("task://083")
        assert_equal f.path, result
      end
    end
  end

  def test_resolve_cmd_to_path_returns_nil_for_non_cmd_protocol
    Dir.chdir(@temp_dir) do
      engine = Ace::Support::Nav::Organisms::NavigationEngine.new
      result = engine.resolve_cmd_to_path("wfi://some/workflow")
      assert_nil result
    end
  end

  def test_resolve_cmd_to_path_returns_nil_on_command_failure
    # Set up a protocol that runs a failing command
    protocols_dir = File.join(@temp_dir, ".ace", "nav", "protocols")
    protocol_config = {
      "protocol" => "task",
      "type" => "cmd",
      "name" => "Task Navigation",
      "enabled" => true,
      "command_template" => "false"  # always exits with failure
    }
    File.write(File.join(protocols_dir, "task.yml"), protocol_config.to_yaml)

    Dir.chdir(@temp_dir) do
      engine = Ace::Support::Nav::Organisms::NavigationEngine.new
      result = engine.resolve_cmd_to_path("task://083")
      assert_nil result
    end
  end

  def test_cli_help_displays_successfully
    stdout_output = capture_io do
      run_cli(["--help"])
    end

    # Help should display ace-support-cli-standard format
    assert_match(/COMMANDS|Commands:|Usage:/, stdout_output[0])
  end
end
