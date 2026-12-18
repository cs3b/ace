# frozen_string_literal: true

require_relative "../../test_helper"

class ListCommandTest < AceAssignTestCase
  def test_list_uses_same_relative_override_as_create_from_nested_cwd
    previous = ENV["CACHE_BASE"]
    Dir.mktmpdir do |root|
      nested = File.join(root, "nested")
      FileUtils.mkdir_p(nested)
      File.write(File.join(root, ".git"), "")
      ENV["CACHE_BASE"] = "records"
      Dir.chdir(nested) do
        cache = Ace::Assign.cache_dir
        FileUtils.mkdir_p(cache)
        executor = Ace::Assign::Organisms::AssignmentExecutor.new
        result = executor.start(create_test_config(cache, name: "nested-store"))
        Ace::Assign::Molecules::AssignmentManager.new.set_current(result[:assignment].id)
        output, = capture_io { Ace::Assign::CLI::Commands::List.new.call(format: "json", all: true) }
        rows = JSON.parse(output)
        assert_equal ["nested-store"], rows.map { |row| row["name"] }
        assert rows.first["is_current"]
        refute File.exist?(File.join(root, "records"))
      end
    end
  ensure
    ENV["CACHE_BASE"] = previous
  end

  def test_list_shows_assignments
    with_temp_cache do |cache_dir|
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = Ace::Assign::Organisms::AssignmentExecutor.new(cache_base: cache_dir)
      config_path = create_test_config(cache_dir)
      executor.start(config_path)

      output = capture_io do
        Ace::Assign::CLI::Commands::List.new.call
      end

      assert_includes output.first, "test-session"
      assert_includes output.first, "paused"
      assert_includes output.first, "next: init"
      assert_includes output.first, "1 assignment(s) found"

      Ace::Assign.reset_config!
    end
  end

  def test_list_no_assignments
    with_temp_cache do |cache_dir|
      Ace::Assign.config["cache_dir"] = cache_dir

      output = capture_io do
        Ace::Assign::CLI::Commands::List.new.call
      end

      assert_includes output.first, "No assignments found"

      Ace::Assign.reset_config!
    end
  end

  def test_list_json_format
    with_temp_cache do |cache_dir|
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = Ace::Assign::Organisms::AssignmentExecutor.new(cache_base: cache_dir)
      config_path = create_test_config(cache_dir)
      executor.start(config_path)

      output = capture_io do
        Ace::Assign::CLI::Commands::List.new.call(format: "json")
      end

      parsed = JSON.parse(output.first)
      assert_instance_of Array, parsed
      assert_equal 1, parsed.size
      assert_equal "test-session", parsed.first["name"]
      assert_equal "paused", parsed.first["state"]
      assert_equal [], parsed.first["active_steps"]
      assert_equal "init", parsed.first["next_step"]

      Ace::Assign.reset_config!
    end
  end

  def test_list_excludes_completed_by_default
    with_temp_cache do |cache_dir|
      Ace::Assign.config["cache_dir"] = cache_dir

      # Create and complete an assignment
      executor = Ace::Assign::Organisms::AssignmentExecutor.new(cache_base: cache_dir)
      config_path = create_test_config(cache_dir, steps: [
        {"name" => "only-step", "instructions" => "Do it"}
      ])
      executor.start(config_path)
      executor.start_step(step_number: "010")
      report_path = create_report(cache_dir, "Done!")
      executor.advance(report_path)

      output = capture_io do
        Ace::Assign::CLI::Commands::List.new.call
      end

      assert_includes output.first, "No active assignments"
      assert_includes output.first, "1 completed"
      assert_includes output.first, "--all"

      Ace::Assign.reset_config!
    end
  end

  def test_list_all_includes_completed
    with_temp_cache do |cache_dir|
      Ace::Assign.config["cache_dir"] = cache_dir

      # Create and complete an assignment
      executor = Ace::Assign::Organisms::AssignmentExecutor.new(cache_base: cache_dir)
      config_path = create_test_config(cache_dir, steps: [
        {"name" => "only-step", "instructions" => "Do it"}
      ])
      executor.start(config_path)
      executor.start_step(step_number: "010")
      report_path = create_report(cache_dir, "Done!")
      executor.advance(report_path)

      output = capture_io do
        Ace::Assign::CLI::Commands::List.new.call(all: true)
      end

      assert_includes output.first, "completed"
      assert_includes output.first, "1 assignment(s) found"

      Ace::Assign.reset_config!
    end
  end

  def test_list_filter_by_task
    with_temp_cache do |cache_dir|
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = Ace::Assign::Organisms::AssignmentExecutor.new(cache_base: cache_dir)
      config_path = create_test_config(cache_dir)
      executor.start(config_path)

      # Match by name
      output = capture_io do
        Ace::Assign::CLI::Commands::List.new.call(task: "test-session")
      end
      assert_includes output.first, "test-session"
      assert_includes output.first, "1 assignment(s) found"

      # No match
      output = capture_io do
        Ace::Assign::CLI::Commands::List.new.call(task: "nonexistent")
      end
      assert_includes output.first, "No assignments found"

      Ace::Assign.reset_config!
    end
  end

  def test_list_tree_format
    with_temp_cache do |cache_dir|
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = Ace::Assign::Organisms::AssignmentExecutor.new(cache_base: cache_dir)
      config_path = create_test_config(cache_dir)
      executor.start(config_path)

      output = capture_io do
        Ace::Assign::CLI::Commands::List.new.call(tree: true)
      end

      # Tree output should contain the assignment name
      assert_includes output.first, "test-session"
      # Should not have table header
      refute_includes output.first, "ID"
      refute_includes output.first, "STATUS"

      Ace::Assign.reset_config!
    end
  end

  def test_list_tree_no_assignments
    with_temp_cache do |cache_dir|
      Ace::Assign.config["cache_dir"] = cache_dir

      output = capture_io do
        Ace::Assign::CLI::Commands::List.new.call(tree: true)
      end

      assert_includes output.first, "No assignments found"

      Ace::Assign.reset_config!
    end
  end

  def test_list_marks_current_assignment
    with_temp_cache do |cache_dir|
      Ace::Assign.config["cache_dir"] = cache_dir

      executor = Ace::Assign::Organisms::AssignmentExecutor.new(cache_base: cache_dir)
      config_path = create_test_config(cache_dir)
      result = executor.start(config_path)

      # Set as current
      manager = Ace::Assign::Molecules::AssignmentManager.new(cache_base: cache_dir)
      manager.set_current(result[:assignment].id)

      output = capture_io do
        Ace::Assign::CLI::Commands::List.new.call
      end

      assert_includes output.first, "* = current selection"

      Ace::Assign.reset_config!
    end
  end

  def test_broken_sibling_stays_visible_without_blocking_healthy_status_or_list
    with_temp_cache do |cache|
      Ace::Assign.config["cache_dir"] = cache
      executor = build_fast_executor(cache_base: cache)
      broken = executor.start(create_test_config(cache, name: "broken"))[:assignment]
      executor.start_step
      executor.finish_step(report_content: "Was present")
      File.delete(File.join(broken.reports_dir, "010-init.r.md"))
      healthy = executor.start(create_test_config(cache, name: "healthy"))[:assignment]

      text = capture_io { Ace::Assign::CLI.start(["status"]) }.first
      assert_includes text, healthy.id
      assert_includes text, broken.id
      rows = JSON.parse(capture_io { Ace::Assign::CLI.start(["list", "--format", "json"]) }.first)
      assert_equal "paused", rows.find { |row| row["id"] == healthy.id }["state"]
      row = rows.find { |entry| entry["id"] == broken.id }
      assert_equal "stalled", row["state"]
      assert_includes row["read_error"], "missing completion report"
      assert_nil row["next_step"]
      info = Ace::Assign::Molecules::AssignmentDiscoverer.new.find_all.find { |item| item.id == broken.id }
      refute info.completed?
      refute info.queue_state.empty?
      refute info.queue_state.complete?
      assert_equal :stalled, info.queue_state.assignment_state
      error = assert_raises(Ace::Assign::StepErrors::InvalidState) do
        Ace::Assign::CLI.start(["status", "--assignment", broken.id])
      end
      assert_includes error.message, "missing completion report"
    ensure
      Ace::Assign.reset_config!
    end
  end
end
