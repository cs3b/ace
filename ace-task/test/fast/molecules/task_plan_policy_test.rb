# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/task/molecules/task_plan_policy"

# Captain 8zhsjs/8zilvs (8zi.t.m4v): under llm.policy.planning: inline the
# plan command is the forbidden external planner and refuses before any model
# call. The policy comes from the versioned project policy (the .ace cascade
# → llm.policy), read from the project root through ace-task's own declared
# configuration closure.
class TaskPlanPolicyTest < AceTaskTestCase
  include Ace::TestSupport::ConfigHelpers

  INLINE = {"llm" => {"policy" => {"model" => "pi:zai/glm-5.4", "planning" => "inline"}}}.freeze
  EXTERNAL = {"llm" => {"policy" => {"model" => "pi:zai/glm-5.4", "planning" => "external"}}}.freeze

  def teardown
    Ace::Support::Fs::Molecules::ProjectRootFinder.clear_cache!
    super
  end

  def test_inline_planning_is_read_from_the_policy
    with_test_config(INLINE) do
      assert_equal true, Ace::Task::Molecules::TaskPlanPolicy.inline_planning?
    end
    with_test_config(EXTERNAL) do
      assert_equal false, Ace::Task::Molecules::TaskPlanPolicy.inline_planning?
    end
    with_test_config({}) do
      assert_equal false, Ace::Task::Molecules::TaskPlanPolicy.inline_planning?,
        "a checkout without llm.policy does not require inline planning"
    end
  end

  def test_refuse_raises_a_cli_error_naming_the_policy_file
    with_test_config(INLINE) do
      error = assert_raises(Ace::Support::Cli::Error) do
        Ace::Task::Molecules::TaskPlanPolicy.refuse_external_planning!(root: "/project")
      end

      assert_equal 1, error.exit_code
      assert_match(/\Aace-task plan refused: \/project\/\.ace\/llm\/config\.yml declares llm\.policy\.planning: inline/, error.message)
      assert_includes error.message, "same-agent planning; no external planner, no ace-task plan, no model call"
      assert_includes error.message, "Derive the implementation plan inline in your own session"
    end
  end

  def test_external_or_absent_policy_does_not_refuse
    with_test_config(EXTERNAL) do
      assert_nil Ace::Task::Molecules::TaskPlanPolicy.refuse_external_planning!(root: "/project")
    end
    with_test_config({}) do
      assert_nil Ace::Task::Molecules::TaskPlanPolicy.refuse_external_planning!(root: "/project")
    end
  end

  def test_inline_planning_refuses_even_when_the_model_half_is_malformed
    with_test_config({"llm" => {"policy" => {"model" => "glm-5.4", "planning" => "inline"}}}) do
      error = assert_raises(Ace::Support::Cli::Error) do
        Ace::Task::Molecules::TaskPlanPolicy.refuse_external_planning!(root: "/project")
      end
      assert_match(/\Aace-task plan refused:/, error.message)
    end
  end

  def test_policy_shapes_that_are_not_inline_do_not_refuse
    [{"llm" => {"policy" => {"model" => "pi:zai/glm-5.4"}}},
     {"llm" => {"policy" => {"model" => "pi:zai/glm-5.4", "planning" => "INLINE"}}},
     {"llm" => {"policy" => {"model" => "pi:zai/glm-5.4", "planning" => "external"}}}].each do |mock|
      with_test_config(mock) do
        assert_nil Ace::Task::Molecules::TaskPlanPolicy.refuse_external_planning!(root: "/project"), mock.inspect
      end
    end
  end

  # The versioned project file is the source: a real `.ace/llm/config.yml`
  # in a project root, read through the cascade, decides for that root only.
  def test_reads_the_versioned_project_file_through_the_cascade
    Dir.mktmpdir("ace-task-plan-policy-") do |project|
      FileUtils.mkdir_p(File.join(project, ".ace", "llm"))
      File.write(File.join(project, ".ace", "llm", "config.yml"), <<~YAML)
        llm:
          policy:
            model: pi:zai/glm-5.4
            planning: inline
      YAML
      other = Dir.mktmpdir("ace-task-plan-policy-other-")

      with_real_config do
        with_test_home(other) do
          assert_equal true, Ace::Task::Molecules::TaskPlanPolicy.inline_planning?(root: project)
          assert_raises(Ace::Support::Cli::Error) do
            Ace::Task::Molecules::TaskPlanPolicy.refuse_external_planning!(root: project)
          end
          assert_equal false, Ace::Task::Molecules::TaskPlanPolicy.inline_planning?(root: other),
            "a root without the policy file is not refused"
        end
      end
    ensure
      FileUtils.remove_entry(other) if other && File.directory?(other)
    end
  end

  private

  # The user tier must not leak the lab's own configuration into the test.
  def with_test_home(home)
    original = ENV["HOME"]
    ENV["HOME"] = home
    yield
  ensure
    ENV["HOME"] = original
  end
end
