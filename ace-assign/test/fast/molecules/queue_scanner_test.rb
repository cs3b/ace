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

  def test_only_pending_scratch_files_are_visible_and_never_runnable
    with_temp_cache do |cache_dir|
      steps_dir = File.join(cache_dir, "steps")
      FileUtils.mkdir_p(steps_dir)
      scanner = Ace::Assign::Molecules::QueueScanner.new
      scratch = File.join(steps_dir, "scratch.st.md")
      File.write(scratch, "---\nname: scratch\nstatus: pending\n---\n\nDo nothing.")
      state = scanner.scan(steps_dir, assignment: @assignment)
      assert_equal ["scratch"], state.pending.map(&:name)
      assert_nil state.next_pending
      assert_nil state.next_workable
      %w[active done failed].each do |status|
        File.write(scratch, "---\nname: scratch\nstatus: #{status}\n---\n")
        assert_raises(Ace::Assign::StepErrors::InvalidState) { scanner.scan(steps_dir, assignment: @assignment) }
      end
    end
  end

  def test_retries_require_one_failed_sibling_per_attempt
    with_temp_cache do |cache_dir|
      steps_dir = File.join(cache_dir, "steps")
      FileUtils.mkdir_p(steps_dir)
      scanner = Ace::Assign::Molecules::QueueScanner.new
      scan = -> { scanner.scan(steps_dir, assignment: @assignment) }
      write = lambda do |id, status, target = nil|
        link = "added_by: retry_of:#{target}\n" if target
        File.write(File.join(steps_dir, "#{id}-build.st.md"), "---\nname: build\nstatus: #{status}\n#{link}---\n\nBuild.")
      end
      write.call("011", "pending", "010")
      assert_raises(Ace::Assign::StepErrors::InvalidState) { scan.call }
      write.call("010", "pending")
      assert_raises(Ace::Assign::StepErrors::InvalidState) { scan.call }
      write.call("011", "failed", "010")
      write.call("010", "failed", "011")
      error = assert_raises(Ace::Assign::StepErrors::InvalidState) { scan.call }
      assert_includes error.message, "Cyclic"
      write.call("011", "pending", "010")
      write.call("010", "failed")
      assert scan.call.recovery_eligible?
      write.call("012", "pending", "010")
      assert_raises(Ace::Assign::StepErrors::InvalidState) { scan.call }
      write.call("011", "failed", "010")
      write.call("012", "pending", "011")
      assert scan.call.recovery_eligible?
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
      [nil, "\xFF".b, "", bytes.sub("Verified", ""), bytes.sub("Verified", "Edited"), bytes.sub("init", "wrong"),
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

  def test_done_steps_reject_report_swaps_even_with_same_name_and_completion_second
    with_temp_cache do |cache|
      executor = build_fast_executor(cache_base: cache)
      assignments = 2.times.map do |index|
        assignment = executor.start(create_test_config(cache, name: "same-#{index}"))[:assignment]
        step = executor.start_step[:started]
        Time.stub(:now, Time.utc(2027, 1, 1)) do
          executor.step_writer.mark_done(step.file_path, report_content: "Verified", reports_dir: assignment.reports_dir)
        end
        assignment
      end
      first, second = assignments
      assert_equal "Verified", executor.queue_scanner.scan(first.steps_dir, assignment: first).done.first.report
      source = File.join(second.reports_dir, "010-init.r.md")
      destination = File.join(first.reports_dir, "010-init.r.md")
      refute_equal File.read(source), File.read(destination)
      FileUtils.cp(source, destination)
      assert_raises(Ace::Assign::StepErrors::InvalidState) do
        executor.queue_scanner.scan(first.steps_dir, assignment: first)
      end
    end
  end

  def test_existing_completed_pair_without_digests_still_requires_matching_identity
    with_temp_cache do |cache|
      assignment = Ace::Assign::Models::Assignment.new(id: "abc123", name: "test",
        source_config: "job.yml", created_at: Time.now, cache_dir: cache)
      step = "---\nname: build\nstatus: done\ncompleted_at: '2026-01-01T10:00:00Z'\n---\nBuild"
      report = "---\nname: build\nstep: '010'\ncompleted_at: '2026-01-01T10:00:00Z'\n---\nVerified"
      scanner = Ace::Assign::Molecules::QueueScanner.new
      scan = lambda do |bytes|
        scanner.scan_captured(assignment: assignment, steps: {"010-build.st.md" => step},
          reports: {"010-build.r.md" => bytes})
      end
      assert_equal "Verified", scan.call(report).done.first.report
      # The original writer stamped the report just before the step, using
      # two clock reads with second precision. The pair may span a tick.
      assert_equal "Verified", scan.call(report.sub("10:00:00", "09:59:59")).done.first.report
      assert_raises(Ace::Assign::StepErrors::InvalidState) { scan.call(report.sub("10:00:00", "09:59:58")) }
      assert_raises(Ace::Assign::StepErrors::InvalidState) { scan.call(report.sub("10:00:00", "10:00:01")) }
      assert_raises(Ace::Assign::StepErrors::InvalidState) { scan.call(report.sub("010", "011")) }
      # An attempt marker with a stripped done-step binding is not legacy.
      new_format = report.sub("name:", "attempt_sha256: abc\nname:")
      assert_raises(Ace::Assign::StepErrors::InvalidState) { scan.call(new_format) }
    end
  end

  def test_completed_pair_from_the_original_writer_survives_repeated_shifts
    with_temp_cache do |cache|
      executor = build_fast_executor(cache_base: cache)
      assignment = executor.start(create_test_config(cache))[:assignment]
      executor.step_renumberer.renumber(assignment.steps_dir, ["010"])
      # The pre-change writer at 253cce0cf emitted neither digest. Preserve
      # its actual report format even after an earlier pending-step rename.
      time = "2026-01-01T10:00:00Z"
      path = File.join(assignment.steps_dir, "011-init.st.md")
      executor.step_writer.update_frontmatter(path, "status" => "done", "completed_at" => time)
      report = "---\nstep: '011'\nname: init\ncompleted_at: '#{time}'\n---\n\nVerified\n"
      File.write(File.join(assignment.reports_dir, "011-init.r.md"), report)
      %w[011 012].each do |number|
        assert_equal "Verified", executor.status[:state].done.first.report
        executor.step_renumberer.renumber(assignment.steps_dir, [number])
      end
      assert_equal "Verified", executor.status[:state].done.first.report
      renamed = File.join(assignment.reports_dir, "013-init.r.md")
      assert_equal report, File.read(renamed)
      File.write(renamed, report.sub("Verified", "Edited"))
      assert_raises(Ace::Assign::StepErrors::InvalidState) { executor.status }
    end
  end

  def test_renumber_before_and_after_completion_keeps_the_number_at_publication
    with_temp_cache do |cache|
      executor = build_fast_executor(cache_base: cache)
      assignment = executor.start(create_test_config(cache))[:assignment]
      executor.step_renumberer.renumber(assignment.steps_dir, ["010"])
      executor.start_step(step_number: "011")
      executor.finish_step(report_content: "Verified")
      bytes = File.read(File.join(assignment.reports_dir, "011-init.r.md"))
      %w[011 012].each do |number|
        executor.step_renumberer.renumber(assignment.steps_dir, [number])
        assert_equal "Verified", executor.status[:state].done.first.report
      end
      assert_equal bytes, File.read(File.join(assignment.reports_dir, "013-init.r.md"))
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
