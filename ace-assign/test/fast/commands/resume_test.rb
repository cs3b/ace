# frozen_string_literal: true

require_relative "../../test_helper"
require "json"

class ResumeTest < AceAssignTestCase
  def with_queue(steps: nil, task: "8zp.t.vce")
    with_temp_cache do |cache|
      @cache = cache
      Ace::Assign.config["cache_dir"] = cache
      @executor = build_fast_executor(cache_base: cache)
      @assignment = @executor.start(create_test_config(cache, steps: steps), task_id: task)[:assignment]
      @id = @assignment.id
      yield
    ensure
      Ace::Assign.reset_config!
    end
  end

  def invoke(command, **options)
    with_fast_command_executor(command, cache_base: @cache) do
      capture_io { command.call(**options) }.first
    end
  end

  def resume(target = @id, format: "json")
    invoke(Ace::Assign::CLI::Commands::Status.new, assignment: target, mode: "resume", format: format)
  end

  def report(number, target = @id)
    invoke(Ace::Assign::CLI::Commands::Step.new, assignment: target, step: number, report: true)
  end

  def test_pinned_resume_keeps_instructions_and_reports_out_of_the_model_until_requested
    with_queue do
      assert_raises(Ace::Support::Cli::Error) { resume(nil) }
      assert_equal "inspect_next", JSON.parse(resume)["action"]
      @executor.start_step
      assert_equal "verify_active", JSON.parse(resume)["action"]
      @executor.finish_step(report_content: "private proof")
      data = JSON.parse(resume)
      assert_equal "8zp.t.vce", data["task_id"]
      assert_equal "020", data.dig("next", "number")
      assert_equal "010", data.dig("latest_report", "number")
      assert_includes resume(format: "table"), "ace-task plan"
      refute_includes resume, "private proof"
      refute_includes resume, "Build the project"
      assert_equal "private proof", report("010")
      assert_raises(Ace::Support::Cli::Error) { report("020") }
      assert_raises(Ace::Support::Cli::Error) { report(nil) }
      assert_raises(Ace::Support::Cli::Error) { report("010", nil) }
      assert_equal data, JSON.parse(resume)
    end
  end

  def test_interrupted_finish_only_exposes_existing_report_without_advancing
    with_queue do
      @executor.start_step
      writer = @executor.step_writer
      original = writer.method(:atomic_write)
      crash = lambda do |path, content|
        original.call(path, content)
        raise IOError, "interrupted"
      end
      writer.stub(:atomic_write, crash) do
        assert_raises(IOError) { @executor.finish_step(report_content: "PR already exists") }
      end
      data = JSON.parse(resume)
      assert_equal "verify_interruption", data["action"]
      assert_equal "010", data.fetch("interrupted").first.fetch("number")
      refute data.key?("next")
      sibling = "#{@id}@020"
      blocked = JSON.parse(resume(sibling))
      assert_equal "blocked_by_assignment_recovery", blocked["action"]
      assert_empty blocked["interrupted"]
      refute blocked.key?("next")
      refute_includes resume(sibling), "010"
      assert_includes resume(sibling, format: "table"), "notify the assignment owner"
      assert_equal "PR already exists", report("010")
      assert_equal data, JSON.parse(resume)
      @executor.finish_step(report_content: "PR already exists", step_number: "010", pinned: true)
      assert_equal "020", JSON.parse(resume).dig("next", "number")
      assert_equal "inspect_next", JSON.parse(resume(sibling))["action"]
      File.open(Dir[File.join(@assignment.reports_dir, "*")].first, "a") { |f| f << "changed" }
      assert_raises(Ace::Assign::StepErrors::InvalidState) { report("010") }
      assert_raises(Ace::Assign::StepErrors::InvalidState) { resume }
    end
  end

  def test_interruption_blocks_even_an_active_sibling
    with_queue do
      first = @executor.start_step.fetch(:started)
      original = File.read(first.file_path)
      @executor.finish_step(report_content: "private proof")
      @executor.start_step
      target = "#{@id}@020"
      assert_equal "verify_active", JSON.parse(resume(target))["action"]
      # Restore the active step to represent a crash just after its report landed.
      File.write(first.file_path, original)
      data = JSON.parse(resume(target))
      assert_equal "020", data.fetch("active").first.fetch("number")
      assert_equal "blocked_by_assignment_recovery", data["action"]
      refute_includes resume(target), "private proof"
    end
  end

  def test_failure_and_retry_are_visible_without_claiming_success
    with_queue(task: nil) do
      @executor.start_step
      @executor.fail("needs verification")
      assert_equal "inspect_failure", JSON.parse(resume)["action"]
      refute JSON.parse(resume).key?("next")
      refute_includes resume(format: "table"), "ace-task plan"
      assert_includes resume(format: "table"), "--mode full"
      refute_includes resume, "needs verification"
      assert_includes invoke(Ace::Assign::CLI::Commands::Status.new, assignment: @id, mode: "full"), "needs verification"
      @executor.retry_step("010")
      assert_equal "010", JSON.parse(resume).dig("next", "retry_of")
      assert_equal "010", JSON.parse(resume).fetch("unresolved").first.fetch("number")
    end
  end

  def test_subtree_excludes_other_reports_and_siblings
    with_queue(steps: [
      {"number" => "010", "name" => "outside", "instructions" => "First"},
      {"number" => "020", "name" => "inside", "instructions" => "Second"},
      {"number" => "030", "name" => "later", "instructions" => "Third"}
    ]) do
      @executor.start_step
      @executor.finish_step(report_content: "outside proof")
      target = "#{@id}@020"
      assert JSON.parse(resume(target))["fork_guide"]
      refute JSON.parse(resume(target)).key?("task_id")
      refute_includes resume(target), "outside"
      refute_includes resume(target), "later"
      assert_raises(Ace::Assign::StepErrors::NotFound) { report("010", target) }
      @executor.start_step
      @executor.finish_step(report_content: "inside proof")
      assert_equal "verify_completion", JSON.parse(resume(target))["action"]
      assert_equal "inside proof", report("020", target)
      assert_equal "inside proof", report("020", "#{@id}@20")
      assert_raises(Ace::Assign::StepErrors::NotFound) { report("010", "#{@id}@20") }
      assert_equal "inspect_next", JSON.parse(resume)["action"]
    end
  end

  def test_explicit_target_must_match_metadata
    with_queue do
      @executor.start_step
      @executor.finish_step(report_content: "private proof")
      file = @assignment.assignment_file
      File.write(file, File.read(file).sub(@id, "wrong-id"))
      assert_raises(Ace::Support::Cli::Error) { resume }
      assert_raises(Ace::Support::Cli::Error) { report("010") }
    end
  end

  def test_fork_routing_does_not_expand_pending_instructions_or_large_history
    steps = 30.times.map { |i| {"name" => "task-#{i}", "instructions" => "secret" * 100} }
    steps.last["context"] = "fork"
    with_queue(steps: steps) do
      data = JSON.parse(resume)
      assert data["fork_guide"]
      assert_equal "0/30", data["progress"]
      refute_includes resume, "task-29"
      refute_includes resume, "secret"
      assert_operator resume.bytesize, :<, 1024
    end
  end
end
