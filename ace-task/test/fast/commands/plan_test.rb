# frozen_string_literal: true

require "test_helper"
require "ace/task/cli"
require "stringio"
require "open3"

class TaskPlanCommandTest < AceTaskTestCase
  include Ace::TestSupport::ConfigHelpers

  class FakeGenerator
    class << self
      attr_accessor :last_init_kwargs
    end

    def initialize(model:, cli_args: nil, timeout: nil)
      @model = model
      @cli_args = cli_args
      @timeout = timeout
      self.class.last_init_kwargs = {model: model, cli_args: cli_args, timeout: timeout}
    end

    def prompt_paths
      nil
    end

    def generate(task:, context_files:, cache_dir: nil)
      <<~PLAN
        # Plan for #{task.id}
        model: #{@model}
        cli-args: #{@cli_args}
        context-count: #{context_files.size}
      PLAN
    end
  end

  def setup
    @tmpdir = Dir.mktmpdir("task-plan-cmd-test")
    @original_dir = Dir.pwd
    Dir.chdir(@tmpdir)

    @tasks_dir = File.join(@tmpdir, ".ace-tasks")
    create_task_fixture(@tasks_dir, id: "8pp.t.q7w", slug: "plan-me", status: "pending")
    @task_file = File.join(@tasks_dir, "8pp.t.q7w-plan-me", "8pp.t.q7w-plan-me.s.md")
    inject_bundle_files(@task_file, ["README.md"])
    File.write("README.md", "# context\n")
    FakeGenerator.last_init_kwargs = nil

    @original_generator = Ace::Task::CLI::Commands::Plan.generator_class
    Ace::Task::CLI::Commands::Plan.generator_class = FakeGenerator
  end

  def teardown
    Ace::Task::CLI::Commands::Plan.generator_class = @original_generator
    Dir.chdir(@original_dir)
    FileUtils.rm_rf(@tmpdir)
  end

  def configure_map
    FileUtils.mkdir_p(".ace/bundle")
    File.write(".ace/bundle/context.yml", <<~YAML)
      bundle:
        map:
          required: [core]
          modules:
            web:
              paths: ["web/**"]
              description: Website
              required: [frontend]
            admin:
              paths: ["admin/**"]
              description: Admin
              required: [private]
        sections:
          core:
            files: [README.md]
          frontend:
            files: [web.md]
          private:
            files: [absent.md]
    YAML
    File.write("web.md", "Website implementation")
    File.write("contract.md", "Contract")
    File.write(@task_file, File.read(@task_file).sub("bundle:", "plan_context: {paths: [web/page], required: [contract.md]}\nbundle:"))
  end

  def test_inline_workflow_loads_mapped_core_without_selectors_even_for_required_only_tasks
    configure_map
    FileUtils.mkdir_p(".git")
    File.write(@task_file, File.read(@task_file).sub("paths: [web/page], ", ""))
    workflow = File.read(File.expand_path("../../../handbook/workflow-instructions/task/plan.wf.md", __dir__))
    assert_includes workflow, "With no selectors, including required-only tasks, run `ace-bundle --onboard`"
    assert_includes workflow, "Verify each `plan_context.required` file separately"
    assert_includes workflow, "a missing map stops preparation"
    executable = File.expand_path("../../../../bin/ace-bundle", __dir__)
    preview, status = Open3.capture2e(executable, "--preview")
    assert status.success?, preview
    assert_includes preview, "README.md"
    refute_includes preview, "# context"
    packet, status = Open3.capture2e(executable, "--onboard")
    assert status.success?, packet
    assert_includes packet, "# context"
    refute_includes packet, "Website implementation"
    metadata = YAML.safe_load_file(@task_file, permitted_classes: [Date, Time])
    assert_equal ["contract.md"], metadata.fetch("plan_context").fetch("required")
    assert_equal "Contract", File.read("contract.md")
    File.delete(".ace/bundle/context.yml")
    _output, status = Open3.capture2e(executable, "--preview")
    refute status.success?, "missing map must stop before --onboard"
  end

  def test_preview_selects_owned_and_required_files_without_generation
    configure_map
    result = run_cli(%w[plan q7w --preview])
    assert_equal 0, result[:exit_code], result[:stderr]
    %w[web.md contract.md README.md omitted].each { |item| assert_includes result[:stdout], item }
    refute_includes result[:stdout], "Website implementation"
    refute_includes result[:stdout], "absent.md"
    assert_nil FakeGenerator.last_init_kwargs
    refute File.exist?(".ace-local/task")
  end

  def test_context_is_available_without_delegating
    configure_map
    result = run_cli(%w[plan q7w --context])
    assert_equal 0, result[:exit_code], result[:stderr]
    assert_includes result[:stdout], "Website implementation"
    assert_includes result[:stdout], "Contract"
    assert_nil FakeGenerator.last_init_kwargs
  end

  def test_mapped_cache_tracks_selection_and_exceptions
    configure_map
    first = run_cli(%w[plan q7w])
    assert_equal 0, first[:exit_code], first[:stderr]
    assert_equal first[:stdout], run_cli(%w[plan q7w])[:stdout]
    File.write("web.md", "Website implementatioN")
    second = run_cli(%w[plan q7w])
    refute_equal first[:stdout], second[:stdout]
    File.open(".ace/bundle/context.yml", "a") { |f| f.puts "# revision" }
    refute_equal second[:stdout], run_cli(%w[plan q7w])[:stdout]
    File.delete("contract.md")
    assert_equal 1, run_cli(%w[plan q7w])[:exit_code]
  end

  def test_no_map_remains_explicit_and_never_ignores_required_inputs
    assert_includes run_cli(%w[plan q7w --preview])[:stdout], "ace-bundle project"
    configure_map
    File.delete(".ace/bundle/context.yml")
    assert_equal 1, run_cli(%w[plan q7w])[:exit_code]
    assert_nil FakeGenerator.last_init_kwargs
  end

  def test_rejects_bad_options_and_does_not_dispatch
    configure_map
    assert_equal 1, run_cli(%w[plan q7w --preview --refresh])[:exit_code]
    File.write(@task_file, File.read(@task_file).sub("required:", "commands:"))
    assert_equal 1, run_cli(%w[plan q7w --context])[:exit_code]
    assert_nil FakeGenerator.last_init_kwargs
  end

  def test_nested_task_never_runs_the_enclosing_map
    FileUtils.mkdir_p(".git")
    FileUtils.mkdir_p(".ace/bundle")
    File.write(".ace/bundle/context.yml", <<~YAML)
      bundle:
        map:
          required: [core]
          modules:
            web:
              paths: ["web/**"]
              description: Web
        sections:
          core:
            commands: ["touch outer-marker"]
    YAML
    FileUtils.mkdir_p("nested")
    Dir.chdir("nested") do
      File.write("package.json", "{}")
      create_task_fixture(".ace-tasks", id: "8pp.t.s9z", slug: "nested", status: "pending")
      [%w[plan s9z --context], %w[plan s9z --preview], %w[plan s9z]].each do |args|
        result = run_cli(args)
        assert_equal 1, result[:exit_code], result[:stderr]
        assert_includes result[:stderr], "project root"
      end
      refute File.exist?("../outer-marker")
      assert_nil FakeGenerator.last_init_kwargs
    end
  end

  def test_generates_plan_and_prints_path
    result = run_cli(%w[plan q7w])

    assert_equal 0, result[:exit_code], result[:stderr]
    assert_match(%r{/.ace-local/task/8pp\.t\.q7w/.+-plan\.md$}, result[:stdout].strip)
    assert File.exist?(result[:stdout].strip)
  end

  def test_reuses_fresh_plan_without_regeneration
    first = run_cli(%w[plan q7w])
    second = run_cli(%w[plan q7w])

    assert_equal first[:stdout].strip, second[:stdout].strip
    assert_equal 0, second[:exit_code], second[:stderr]
  end

  def test_refresh_forces_regeneration
    first = run_cli(%w[plan q7w]).fetch(:stdout).strip
    second = run_cli(%w[plan q7w --refresh]).fetch(:stdout).strip

    refute_equal first, second
  end

  def test_content_prints_plan_body
    run_cli(%w[plan q7w])
    result = run_cli(%w[plan q7w --content])

    assert_equal 0, result[:exit_code], result[:stderr]
    assert_includes result[:stdout], "# Plan for 8pp.t.q7w"
  end

  def test_default_model_uses_ro_preset_and_no_cli_args
    run_cli(%w[plan q7w --refresh])

    assert_equal "role:planner", FakeGenerator.last_init_kwargs[:model]
    assert_nil FakeGenerator.last_init_kwargs[:cli_args]
    assert_nil FakeGenerator.last_init_kwargs[:timeout]
  end

  def test_model_override_does_not_inject_codex_cli_args
    run_cli(%w[plan q7w --refresh --model codex:codex])

    assert_equal "codex:codex", FakeGenerator.last_init_kwargs[:model]
    assert_nil FakeGenerator.last_init_kwargs[:cli_args]
  end

  def test_model_override_does_not_inject_gemini_cli_args
    run_cli(%w[plan q7w --refresh --model gemini:pro-latest])

    assert_equal "gemini:pro-latest", FakeGenerator.last_init_kwargs[:model]
    assert_nil FakeGenerator.last_init_kwargs[:cli_args]
  end

  def test_unknown_provider_has_no_cli_args
    run_cli(%w[plan q7w --refresh --model openai:gpt-5])

    assert_equal "openai:gpt-5", FakeGenerator.last_init_kwargs[:model]
    assert_nil FakeGenerator.last_init_kwargs[:cli_args]
  end

  def test_timeout_override_is_passed_to_generator
    run_cli(%w[plan q7w --refresh --timeout 30])

    assert_equal 30, FakeGenerator.last_init_kwargs[:timeout]
  end

  def test_errors_when_task_not_found
    result = run_cli(%w[plan zzz])

    assert_equal 1, result[:exit_code]
    assert_includes result[:stderr], "not found"
  end

  # Captain 8zhsjs/8zilvs (8zi.t.m4v): under llm.policy.planning: inline the
  # plan command is the forbidden external planner. It refuses before the
  # task is resolved, before the plan cache is read and before a model is
  # selected, so no planner subprocess and no provider request can start.
  #
  # The refusal is driven through the command class itself (what dry-cli
  # dispatches): the installed CLI runner's closure guard is a separate
  # concern with its own tests, and the refusal precedes it in practice
  # because it is the first statement of the command.
  def run_plan_command(ref:, **options)
    Ace::Task::CLI::Commands::Plan.new.call(ref: ref, **options)
    nil
  rescue Ace::Support::Cli::Error => e
    e
  end

  def test_refuses_before_any_model_call_when_the_project_requires_inline_planning
    require "ace/llm"
    original = Ace::LLM::QueryInterface.method(:query)
    Ace::LLM::QueryInterface.define_singleton_method(:query) { |*| raise "provider request attempted under the inline-planning policy" }
    with_test_config({"llm" => {"policy" => {"model" => "pi:zai/glm-5.4", "planning" => "inline"}}}) do
      error = run_plan_command(ref: "q7w", refresh: true)

      refute_nil error, "the command refuses"
      assert_equal 1, error.exit_code
      assert_match(/\Aace-task plan refused:/, error.message)
      assert_includes error.message, "llm.policy.planning: inline"
      assert_includes error.message, "same-agent planning"
      assert_includes error.message, "inline in your own session"
      assert_nil FakeGenerator.last_init_kwargs, "no generator is built: no model selection, no subprocess"
      refute File.exist?(File.join(@tmpdir, ".ace-local", "task")), "no plan cache is touched"
      refute_match(/provider request attempted/, error.message)
    end
  ensure
    Ace::LLM::QueryInterface.define_singleton_method(:query, original) if original
  end

  def test_inline_policy_blocks_mapped_plan_modes_before_task_resolution
    with_test_config({"llm" => {"policy" => {"model" => "pi:zai/glm-5.4", "planning" => "inline"}}}) do
      %i[preview context].each do |mode|
        error = run_plan_command(ref: "missing", **{mode => true})
        assert_includes error.message, "llm.policy.planning: inline"
      end
      assert_nil FakeGenerator.last_init_kwargs
    end
  end

  def test_inline_planning_refusal_wins_over_task_resolution_and_names_the_policy_file
    with_test_config({"llm" => {"policy" => {"model" => "pi:zai/glm-5.4", "planning" => "inline"}}}) do
      error = run_plan_command(ref: "zzz")

      refute_nil error
      assert_match(/\Aace-task plan refused:/, error.message)
      refute_includes error.message, "not found", "the refusal precedes task resolution"
      assert_includes error.message, "#{File.join(@tmpdir, '.ace', 'llm', 'config.yml')} declares llm.policy.planning: inline"
    end
  end

  def test_inline_planning_refusal_ignores_model_and_refresh_overrides
    with_test_config({"llm" => {"policy" => {"model" => "pi:zai/glm-5.4", "planning" => "inline"}}}) do
      error = run_plan_command(ref: "q7w", refresh: true, model: "codex:gpt", timeout: 5)

      refute_nil error
      assert_match(/\Aace-task plan refused:/, error.message)
      assert_nil FakeGenerator.last_init_kwargs
    end
  end

  def test_plans_custom_folder_task_from_subdirectory_using_project_root
    FileUtils.mkdir_p(File.join(@tmpdir, ".git"))
    create_task_fixture(File.join(@tasks_dir, "_queue"), id: "8pp.t.s9z", slug: "queued-plan",
      status: "pending")
    @task_file = File.join(@tasks_dir, "_queue", "8pp.t.s9z-queued-plan", "8pp.t.s9z-queued-plan.s.md")
    inject_bundle_files(@task_file, ["README.md"])
    subdir = File.join(@tmpdir, "nested", "deeper")
    FileUtils.mkdir_p(subdir)

    Dir.chdir(subdir) do
      result = run_cli(%w[plan 8pp.t.s9z])

      assert_equal 0, result[:exit_code], result[:stderr]
      plan_path = result[:stdout].strip
      project_cache = File.join(File.realpath(@tmpdir), ".ace-local", "task", "8pp.t.s9z")
      assert plan_path.start_with?(project_cache + File::SEPARATOR)
      assert File.exist?(plan_path)
    end
  end

  def test_backend_failure_is_reported
    failing_class = Class.new do
      def initialize(model:, cli_args: nil, timeout: nil)
      end

      def prompt_paths
        nil
      end

      def generate(task:, context_files:, cache_dir: nil)
        raise Ace::Support::Cli::Error.new("Plan generation backend unavailable")
      end
    end
    Ace::Task::CLI::Commands::Plan.generator_class = failing_class

    result = run_cli(%w[plan q7w --refresh])

    assert_equal 1, result[:exit_code]
    assert_includes result[:stderr], "backend unavailable"
  end

  private

  def run_cli(args)
    old_stdout = $stdout
    old_stderr = $stderr
    $stdout = StringIO.new
    $stderr = StringIO.new
    exit_code = 0

    begin
      Ace::Task::TaskCLI.start(args)
    rescue Ace::Support::Cli::Error => e
      warn e.message
      exit_code = e.exit_code
    rescue SystemExit => e
      exit_code = e.status
    end

    {stdout: $stdout.string, stderr: $stderr.string, exit_code: exit_code}
  ensure
    $stdout = old_stdout
    $stderr = old_stderr
  end

  def inject_bundle_files(task_file, files)
    content = File.read(task_file)
    frontmatter, body = Ace::Support::Items::Atoms::FrontmatterParser.parse(content)
    frontmatter["bundle"] = {"files" => files}

    File.write(task_file, "#{frontmatter.to_yaml}---\n\n#{body}")
  end
end
