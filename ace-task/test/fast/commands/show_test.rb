# frozen_string_literal: true

require "test_helper"
require "ace/task/cli"
require "tmpdir"

class ShowCommandTest < AceTaskTestCase
  def setup
    @tmpdir = Dir.mktmpdir("task-show-cmd-test")
    @original_dir = Dir.pwd
    Dir.chdir(@tmpdir)

    # Create a task first
    @tasks_dir = File.join(@tmpdir, ".ace-tasks")
    FileUtils.mkdir_p(@tasks_dir)

    @task_dir = File.join(@tasks_dir, "8pp.t.q7w-fix-login")
    FileUtils.mkdir_p(@task_dir)
    File.write(File.join(@task_dir, "8pp.t.q7w-fix-login.s.md"), <<~CONTENT)
      ---
      id: 8pp.t.q7w
      status: pending
      ---

      # Fix Login Bug

      The login form is broken.
    CONTENT
  end

  def teardown
    Dir.chdir(@original_dir)
    FileUtils.rm_rf(@tmpdir)
  end

  def test_show_by_full_id
    output = capture_io do
      Ace::Task::TaskCLI.start(["show", "8pp.t.q7w"])
    end.first

    assert_match(/8pp\.t\.q7w/, output)
    assert_match(/Fix Login Bug/, output)
    assert_match(/pending/, output)
  end

  def test_show_by_suffix_shortcut
    output = capture_io do
      Ace::Task::TaskCLI.start(["show", "q7w"])
    end.first

    assert_match(/8pp\.t\.q7w/, output)
  end

  def test_show_by_short_ref
    output = capture_io do
      Ace::Task::TaskCLI.start(["show", "t.q7w"])
    end.first

    assert_match(/8pp\.t\.q7w/, output)
  end

  def test_show_path_option
    output = capture_io do
      Ace::Task::TaskCLI.start(["show", "q7w", "--path"])
    end.first

    assert output.strip.end_with?(".s.md")
  end

  def test_show_content_option
    output = capture_io do
      Ace::Task::TaskCLI.start(["show", "q7w", "--content"])
    end.first

    assert_match(/# Fix Login Bug/, output)
    assert_match(/The login form is broken/, output)
  end

  def test_show_tree_option
    output = capture_io do
      Ace::Task::TaskCLI.start(["show", "q7w", "--tree"])
    end.first

    assert_match(/8pp\.t\.q7w/, output)
    assert_match(/Fix Login Bug/, output)
  end

  def test_require_unique_rejects_ambiguous_tasks_and_subtask_parents
    FileUtils.cp_r(@task_dir, File.join(@tasks_dir, "8pq.t.q7w-another"))
    ["q7w", "t.q7w", "q7w.a"].each do |ref|
      error = assert_raises(Ace::Support::Cli::Error) do
        Ace::Task::TaskCLI.start(["show", ref, "--require-unique", "--path"])
      end
      assert_match(/Ambiguous task .*8pp.t.q7w.*8pq.t.q7w/, error.message)
    end
    full = capture_io { Ace::Task::TaskCLI.start(["show", "8pp.t.q7w", "--require-unique", "--path"]) }.first
    assert_includes full, "8pp.t.q7w-fix-login.s.md"
    FileUtils.cp_r(@task_dir, File.join(@tasks_dir, "8pp.t.q7w-duplicate"))
    assert_raises(Ace::Support::Cli::Error) do
      Ace::Task::TaskCLI.start(["show", "8pp.t.q7w", "--require-unique"])
    end
  end

  def test_require_unique_rejects_mismatched_metadata_and_duplicate_child_folders
    path = File.join(@task_dir, "8pp.t.q7w-fix-login.s.md")
    File.write(path, File.read(path).sub("8pp.t.q7w", "8pq.t.q7w"))
    error = assert_raises(Ace::Support::Cli::Error) do
      Ace::Task::TaskCLI.start(["show", "8pp.t.q7w", "--require-unique"])
    end
    assert_includes error.message, "mismatched spec ID"
    %w[a-one a-two].each do |name|
      FileUtils.mkdir_p(File.join(@task_dir, name))
      File.write(File.join(@task_dir, name, "8pp.t.q7w.a-child.s.md"), "# Child")
    end
    error = assert_raises(Ace::Support::Cli::Error) do
      Ace::Task::TaskCLI.start(["show", "8pp.t.q7w.a", "--require-unique"])
    end
    assert_includes error.message, "Ambiguous task"
    assert_includes error.message, "a-one"
    assert_includes error.message, "a-two"
  end

  def test_require_unique_rejects_multiple_primary_specs_in_one_folder
    names = %w[8pp.t.q7w-fix-login.s.md 8pp.t.q7w-second.s.md]
    FileUtils.cp(File.join(@task_dir, names.first), File.join(@task_dir, names.last))
    assert_ambiguous_specs("8pp.t.q7w", names)
    ordinary = capture_io { Ace::Task::TaskCLI.start(["show", "q7w", "--path"]) }.first
    assert_equal names.first, File.basename(ordinary.strip)
    File.unlink(File.join(@task_dir, names.last))
    File.write(File.join(@task_dir, "8pp.t.q7w.a-child.s.md"), "# Child")
    File.write(File.join(@task_dir, "alternative.s.md"), "# Alternative")
    unique = capture_io { Ace::Task::TaskCLI.start(["show", "q7w", "--path", "--require-unique"]) }.first
    assert_equal names.first, File.basename(unique.strip)
  end

  def test_require_unique_checks_child_specs_and_legacy_fallback
    child = File.join(@task_dir, "a-child")
    FileUtils.mkdir_p(child)
    names = %w[8pp.t.q7w.a-first.s.md 8pp.t.q7w.a-second.s.md]
    names.each { |name| File.write(File.join(child, name), "# Child") }
    assert_ambiguous_specs("8pp.t.q7w.a", names)
    names.each { |name| File.unlink(File.join(child, name)) }

    legacy = %w[a.s.md other.s.md]
    legacy.each { |name| File.write(File.join(child, name), "# Child") }
    assert_ambiguous_specs("q7w.a", legacy)
    File.unlink(File.join(child, legacy.last))
    File.write(File.join(child, "a.idea.s.md"), "# Idea")
    output = capture_io { Ace::Task::TaskCLI.start(["show", "q7w.a", "--require-unique", "--path"]) }.first
    assert_equal "a.s.md", File.basename(output.strip)
  end

  def test_require_unique_does_not_substitute_another_task_for_a_missing_spec
    File.unlink(File.join(@task_dir, "8pp.t.q7w-fix-login.s.md"))
    %w[8pp.t.q7w.a-child.s.md 8pp.t.zzz-other.s.md].each do |name|
      file = File.join(@task_dir, name)
      File.write(file, "# Other task without metadata")
      error = assert_raises(Ace::Support::Cli::Error) do
        capture_io { Ace::Task::TaskCLI.start(["show", "q7w", "--require-unique", "--path"]) }
      end
      assert_includes error.message, "not found"
      File.unlink(file)
    end
  end

  def test_require_unique_distinguishes_nested_specs_from_their_parent
    child = File.join(@task_dir, "0-child")
    deep = File.join(child, "a-deep")
    FileUtils.mkdir_p(deep)
    filename = "8pp.t.q7w.0.a-deep.s.md"
    File.write(File.join(child, "8pp.t.q7w.0-child.s.md"), "# Child")
    File.write(File.join(deep, filename), "# Nested")
    output = capture_io { Ace::Task::TaskCLI.start(["show", "8pp.t.q7w.0.a", "--require-unique", "--path"]) }.first
    assert_equal File.realpath(File.join(deep, filename)), File.realpath(output.strip)
    File.unlink(File.join(child, "8pp.t.q7w.0-child.s.md"))
    File.write(File.join(child, filename), "# Wrong level")
    assert_raises(Ace::Support::Cli::Error) do
      capture_io { Ace::Task::TaskCLI.start(["show", "8pp.t.q7w.0", "--require-unique", "--path"]) }
    end
  end

  def test_show_not_found_raises_error
    assert_raises(Ace::Support::Cli::Error) do
      capture_io do
        Ace::Task::TaskCLI.start(["show", "xxx"])
      end
    end
  end

  private

  def assert_ambiguous_specs(ref, names)
    error = assert_raises(Ace::Support::Cli::Error) do
      capture_io { Ace::Task::TaskCLI.start(["show", ref, "--require-unique", "--path"]) }
    end
    assert_includes error.message, "Ambiguous task"
    names.each { |name| assert_includes error.message, name }
  end
end
