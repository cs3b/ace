# frozen_string_literal: true

require_relative "../../test_helper"

class QueueScannerTest < AceAssignTestCase
  def setup
    super
    @assignment = Ace::Assign::Models::Assignment.new(
      id: "abc123",
      name: "test",
      created_at: Time.now,
      source_config: "job.yaml"
    )
  end

  def test_scan_empty_directory
    with_temp_cache do |cache_dir|
      steps_dir = File.join(cache_dir, "steps")
      FileUtils.mkdir_p(steps_dir)

      scanner = Ace::Assign::Molecules::QueueScanner.new
      state = scanner.scan(steps_dir, assignment: @assignment)

      assert state.empty?
      assert_equal 0, state.size
    end
  end

  def test_scan_with_steps
    with_temp_cache do |cache_dir|
      steps_dir = File.join(cache_dir, "steps")
      FileUtils.mkdir_p(steps_dir)

      complete_fixture(steps_dir, "010-init")
      File.write(File.join(steps_dir, "020-build.st.md"), <<~MD)
        ---
        name: build
        status: active
        ---

        Build project.
      MD

      scanner = Ace::Assign::Molecules::QueueScanner.new
      state = scanner.scan(steps_dir, assignment: @assignment)

      assert_equal 2, state.size
      assert_equal "010", state.steps.first.number
      assert_equal :done, state.steps.first.status
      assert_equal "020", state.current.number
    end
  end

  def test_scan_sorts_correctly
    with_temp_cache do |cache_dir|
      steps_dir = File.join(cache_dir, "steps")
      FileUtils.mkdir_p(steps_dir)

      # Create files out of order
      File.write(File.join(steps_dir, "030-third.st.md"), "---\nname: third\nstatus: pending\n---\nThird")
      complete_fixture(steps_dir, "010-first")
      complete_fixture(steps_dir, "020-second")

      scanner = Ace::Assign::Molecules::QueueScanner.new
      state = scanner.scan(steps_dir, assignment: @assignment)

      assert_equal ["010", "020", "030"], state.steps.map(&:number)
    end
  end

  def test_step_numbers
    with_temp_cache do |cache_dir|
      steps_dir = File.join(cache_dir, "steps")
      FileUtils.mkdir_p(steps_dir)

      complete_fixture(steps_dir, "010-init")
      File.write(File.join(steps_dir, "020-build.st.md"), "---\nname: build\nstatus: pending\n---\nBuild")

      scanner = Ace::Assign::Molecules::QueueScanner.new
      numbers = scanner.step_numbers(steps_dir)

      assert_includes numbers, "010"
      assert_includes numbers, "020"
    end
  end

  def test_current_step
    with_temp_cache do |cache_dir|
      steps_dir = File.join(cache_dir, "steps")
      FileUtils.mkdir_p(steps_dir)

      complete_fixture(steps_dir, "010-init")
      File.write(File.join(steps_dir, "020-build.st.md"), "---\nname: build\nstatus: active\n---\nBuild")

      scanner = Ace::Assign::Molecules::QueueScanner.new
      current = scanner.current(steps_dir, assignment: @assignment)

      assert_equal "020", current.number
      assert_equal "build", current.name
    end
  end

  def test_scan_parses_fork_provider
    with_temp_cache do |cache_dir|
      steps_dir = File.join(cache_dir, "steps")
      FileUtils.mkdir_p(steps_dir)

      File.write(File.join(steps_dir, "020-research.st.md"), <<~MD)
        ---
        name: research
        status: active
        context: fork
        fork:
          provider: claude:sonnet@yolo
          mode: tmux
        ---

        Run research.
      MD

      scanner = Ace::Assign::Molecules::QueueScanner.new
      state = scanner.scan(steps_dir, assignment: @assignment)
      step = state.find_by_number("020")

      assert_equal "fork", step.context
      assert_equal "claude:sonnet@yolo", step.fork_provider
      assert_equal "tmux", step.fork_mode
    end
  end

  def test_invalid_or_missing_evidence_is_never_skipped_in_live_or_captured_scans
    with_temp_cache do |cache_dir|
      executor = build_fast_executor(cache_base: cache_dir)
      assignment = executor.start(create_test_config(cache_dir))[:assignment]
      executor.start_step
      executor.finish_step(report_content: "Verified")
      step = File.join(assignment.steps_dir, "010-init.st.md")
      report = File.join(assignment.reports_dir, "010-init.r.md")
      bytes = File.read(report)
      scanner = executor.queue_scanner
      [nil, "\xFF".b, "", bytes.sub("Verified", ""), bytes.sub("init", "wrong"),
        bytes.sub("010", "011"), bytes.sub("completed_at:", "other:")].each do |bad|
        bad ? File.binwrite(report, bad) : File.delete(report)
        assert_raises(Ace::Assign::StepErrors::InvalidState) { executor.start_step }
        assert_raises(Ace::Assign::StepErrors::InvalidState) do
          scanner.scan_captured(assignment: assignment, steps: {File.basename(step) => File.read(step)},
            reports: bad ? {File.basename(report) => bad} : {})
        end
      end
      File.write(report, bytes)
      File.binwrite(step, "\xff".b)
      assert_raises(Ace::Assign::StepErrors::InvalidState) { executor.status }
    end
  end

  def test_real_renumber_retains_the_report_but_unmatched_rename_is_blocked
    with_temp_cache do |cache_dir|
      executor = build_fast_executor(cache_base: cache_dir)
      assignment = executor.start(create_test_config(cache_dir))[:assignment]
      executor.start_step
      executor.finish_step(report_content: "Verified")
      executor.step_renumberer.renumber(assignment.steps_dir, ["010"])
      assert_equal "Verified", executor.status[:state].find_by_number("011").report
      File.rename(File.join(assignment.steps_dir, "011-init.st.md"), File.join(assignment.steps_dir, "011-bad.st.md"))
      assert_raises(Ace::Assign::StepErrors::InvalidState) { executor.status }
    end
  end

  private

  def complete_fixture(steps_dir, ref)
    reports = File.join(File.dirname(steps_dir), "reports")
    FileUtils.mkdir_p(reports)
    number, name = ref.split("-")
    writer = Ace::Assign::Molecules::StepWriter.new
    step = writer.create(steps_dir: steps_dir, number: number, name: name, instructions: name, status: :active)
    writer.mark_done(step, report_content: "Verified", reports_dir: reports)
  end
end
