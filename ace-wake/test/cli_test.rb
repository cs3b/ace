# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "timeout"

class WatchCliTest < Minitest::Test
  CLI = File.expand_path("../exe/ace-watch", __dir__)

  def setup
    @root = Dir.mktmpdir("ace-watch-cli-")
    FileUtils.mkdir_p(File.join(@root, "bin"))
    # Bundler setup prepends its executable directory again in child
    # Rubies. Keep the synthetic observer first, including runner re-entry.
    @env = {"PATH" => "#{@root}/bin:#{ENV.fetch('PATH')}", "RUBYOPT" => nil, "BUNDLE_GEMFILE" => nil,
      "RUBYLIB" => File.expand_path("../../ace-runtime/lib", __dir__)}
    fixture = <<~RUBY
      #!#{RbConfig.ruby}
      require "json"
      name = ARGV.first == "observe" ? "observation.json" : "receipt.json"
      abort "private provider failure MUST NOT LEAK" if File.exist?("fail-source")
      sleep 0.15 if File.exist?("slow-source")
      puts File.read(name)
    RUBY
    File.write(File.join(@root, "bin/ace-overseer"), fixture)
    File.chmod(0o700, File.join(@root, "bin/ace-overseer"))
    File.write(File.join(@root, "eyes.json"), JSON.generate({intervalSeconds: 1}))
    observe([])
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def invoke(*args, input: "")
    Open3.capture3(@env, RbConfig.ruby, CLI, *args, stdin_data: input, chdir: @root)
  end

  def call(*args)
    out, err, status = invoke("--json", *args)
    assert status.success?, "#{args.inspect}: #{out}\n#{err}"
    JSON.parse(out)
  end

  def observe(rows, sources = {tasks: {status: "ok"}})
    File.write(File.join(@root, "observation.json"), JSON.generate({schema: "ace.hitl.observation/v1", events: rows, sources: sources}))
  end

  def event(revision = "b", status = "pending")
    {key: "a" * 64, revision: revision * 64, id: "event1", source_id: "t1", type: "task", status: status}
  end

  def start
    call("eyes", "start", "--config", "eyes.json")
  end

  def state
    JSON.parse(File.read(File.join(@root, ".ace-local/wake/self/state.json")))
  end

  def test_help_and_version_are_standalone_without_creating_state
    out, _, status = invoke("--help")
    assert status.success?
    assert_includes out, "ace-watch"
    out, _, status = invoke("--version")
    assert status.success?
    assert_equal "ace-watch #{Ace::Wake::VERSION}\n", out
    refute File.exist?(File.join(@root, ".ace-local"))
  end

  def test_unchanged_change_repeat_new_failure_exact_ack_and_restart
    start
    assert_empty call("eyes", "observe")["text"]
    observe([event])
    first = call("eyes", "observe")
    assert_equal 1, first["events"].length
    assert_includes first["text"], "task t1"
    assert_operator first["text"].bytesize, :<=, 2048
    refute_match(/[a-f0-9]{64}/, first["text"])
    assert_empty call("eyes", "observe")["text"]
    observe([event("c", "failed")])
    assert_equal 1, call("eyes", "observe")["events"].length
    _, err, status = invoke("eyes", "ack", "t1", "--revision", "b" * 64)
    refute status.success?
    assert_includes err, "newer work retained"
    assert_equal "c" * 64, state.dig("eyes", "pending", "a" * 64, "revision")
    call("eyes", "ack", "t1", "--revision", "c" * 64)
    assert_empty call("eyes", "observe")["text"]
    assert_empty call("eyes", "status")["pending"]
  end

  def test_operator_status_never_presents_a_model_revision
    start; observe([event])
    call("--target", "pi:one", "delivery", "ready")
    sent = call("--target", "pi:one", "eyes", "observe")
    call("--target", "pi:one", "delivery", "confirm", sent.fetch("events").first.fetch("id"))
    observe([event("c", "failed")])
    call("--target", "pi:one", "delivery", "busy")
    call("--target", "pi:one", "eyes", "observe")
    call("eyes", "status")
    call("--target", "pi:one", "eyes", "ack", "t1")
    assert_equal "c" * 64, state.dig("eyes", "pending", "a" * 64, "revision")
    assert_equal "b" * 64, state.dig("eyes", "acknowledged", "a" * 64)
  end

  def test_terminal_delivery_does_not_suppress_a_separate_target
    start; observe([event]); call("eyes", "observe")
    call("--target", "pi:one", "delivery", "ready")
    assert_equal 1, call("--target", "pi:one", "eyes", "observe")["events"].length
    assert_empty call("--target", "pi:one", "eyes", "observe")["events"]
  end

  def test_private_state_and_actor_path_validation
    start
    p = File.join(@root, ".ace-local/wake/self/state.json")
    assert_equal 0o600, File.stat(p).mode & 0o777
    assert_equal 0o700, File.stat(File.dirname(p)).mode & 0o777
    _, _, status = invoke("--actor", "../other", "status")
    refute status.success?
    FileUtils.mkdir_p(File.join(@root, ".ace-local/wake/unsafe"), mode: 0o755)
    _, _, status = invoke("--actor", "unsafe", "eyes", "start", "--config", "eyes.json")
    refute status.success?
  end

  def test_operational_failure_is_not_silence_or_private_stderr
    start
    File.write(File.join(@root, "fail-source"), "")
    out, err, status = invoke("eyes", "observe")
    refute status.success?
    assert_empty out
    assert_includes err, "Observation unavailable"
    refute_includes err, "MUST NOT LEAK"
    assert state.dig("eyes", "observationUnavailable")
  end

  def test_report_owner_acknowledges_only_completed_exact_revisions
    start; observe([event]); call("eyes", "observe")
    receipt = {dry_run: false, counts: {success: 1}, outcomes: [{key: "a" * 64, revision: "b" * 64,
      event_id: "event1", acknowledge: true, accepted: true, cleanup: "pending", status: "error"}]}
    File.write(File.join(@root, "receipt.json"), JSON.generate(receipt))
    call("eyes", "process-reports")
    assert_equal 1, state.dig("eyes", "pending").length
    receipt[:outcomes][0][:cleanup] = "complete"
    File.write(File.join(@root, "receipt.json"), JSON.generate(receipt))
    call("eyes", "process-reports")
    assert_empty state.dig("eyes", "pending")
  end

  def test_deadline_cancel_retire_and_explicit_resume
    start
    call("eyes", "deadline", "review", "attempt1", "0")
    assert_includes call("eyes", "observe")["text"], "deadline:review"
    call("eyes", "cancel", "review")
    assert_empty state.dig("eyes", "deadlines")
    call("delivery", "quota", "--message", "429 quota")
    _, _, status = invoke("eyes", "resume")
    refute status.success?
    call("eyes", "resume", "--quota-verified")
    assert_nil state.dig("eyes", "breaker")
    call("eyes", "retire")
    assert state.dig("eyes", "retired")
  end

  def test_subscription_commands_validate_and_preserve_redaction
    File.write(File.join(@root, "file.txt"), "start")
    call("watch", "add", "file", "--path", "file.txt", "--message", "changed", "--redact")
    assert_includes call("watch", "list")["text"], "file"
    delta = [{path: File.join(@root, "file.txt"), kind: "modified", before: "a", after: "b", excerpt: "SECRET"}]
    result = call("watch", "notify", "file", "--delta", JSON.generate(delta))
    refute_includes JSON.generate(result), "SECRET"
    refute_includes JSON.generate(state), "SECRET"
    call("watch", "remove", "file")
    assert_empty state.dig("subscriptions", "watches")
    call("loop", "add", "timer", "--interval", "0.01", "--message", "tick")
    assert_includes call("loop", "tick", "timer")["text"], "tick"
    call("loop", "remove", "timer")
    assert_empty state.dig("subscriptions", "loops")
  end

  def test_full_status_names_runner_subscriptions_and_health_within_the_text_bound
    start
    call("loop", "add", "timer", "--interval", "1", "--message", "tick")
    result = call("status")
    assert_includes result["text"], "actor self"
    assert_includes result["text"], "runner stopped"
    assert_includes result["text"], "0 watches (0 failed), 1 loops"
    assert_includes result["text"], "sources: 1 ok"
    assert_operator result["text"].bytesize, :<=, 2048
    assert_operator result["text"].lines.length, :<=, 10
  end

  def test_large_watch_delta_uses_stdin_without_argument_size_limits
    File.write(File.join(@root, "file.txt"), "start")
    call("watch", "add", "file", "--path", "file.txt", "--message", "changed", "--redact")
    delta = [{path: File.join(@root, "file.txt"), kind: "modified", before: "a", after: "b", excerpt: "SECRET" * 30_000}]
    out, error, status = invoke("--json", "watch", "notify", "file", "--delta-stdin", input: JSON.generate(delta))
    assert status.success?, error
    assert_equal 1, JSON.parse(out).fetch("events").length
    refute_includes JSON.generate(state), "SECRET"
  end

  def test_readonly_status_does_not_create_actor_files_or_present_revisions
    call("eyes", "status")
    refute File.exist?(File.join(@root, ".ace-local"))
    start
    before = File.binread(File.join(@root, ".ace-local/wake/self/state.json"))
    call("eyes", "status")
    assert_equal before, File.binread(File.join(@root, ".ace-local/wake/self/state.json"))
  end

  def test_concurrent_observation_cannot_overwrite_or_discard_a_newer_ack_revision
    start; observe([event]); call("eyes", "observe")
    observe([event("c", "failed")]); File.write(File.join(@root, "slow-source"), "")
    before = state.dig("eyes", "window", "count")
    observation = Thread.new { invoke("eyes", "observe") }
    Timeout.timeout(5) { sleep 0.005 until state.dig("eyes", "window", "count") > before }
    _, error, ack = invoke("eyes", "ack", "t1", "--revision", "b" * 64)
    _, _, observed = observation.value
    assert observed.success?
    refute ack.success?
    assert_includes error, "newer work retained"
    assert_equal "c" * 64, state.dig("eyes", "pending", "a" * 64, "revision")
  end

  def test_explicit_resume_retries_uncertain_delivery_without_repeating_acknowledged_work
    start; observe([event])
    call("--target", "pi:one", "delivery", "ready")
    first = call("--target", "pi:one", "eyes", "observe")
    call("--target", "pi:one", "delivery", "uncertain")
    call("--target", "pi:one", "eyes", "observe")
    assert_equal "notification-unconfirmed", state.dig("eyes", "breaker", "reason")
    retry_result = call("--target", "pi:one", "eyes", "resume", "--quota-verified")
    assert_equal 1, retry_result["events"].length
    assert_equal retry_result["events"].first["text"], retry_result["text"]
    refute_equal first["events"].first["id"], retry_result["events"].first["id"]
    call("eyes", "ack", "t1", "--revision", "b" * 64)
    assert_empty call("--target", "pi:one", "eyes", "observe")["events"]
  end

  def test_unknown_ack_and_unseen_model_ack_are_refused_without_side_effects
    start; observe([event]); call("eyes", "observe")
    before = state.dig("eyes", "pending")
    _, _, unknown = invoke("eyes", "ack", "missing", "--revision", "b" * 64)
    _, _, unseen = invoke("--target", "pi:one", "eyes", "ack", "t1")
    refute unknown.success?
    refute unseen.success?
    assert_equal before, state.dig("eyes", "pending")
  end

  def test_legacy_import_is_once_only_and_preserves_pending_and_acknowledged
    start; observe([event]); call("eyes", "observe")
    snapshot = state
    out, err, status = invoke("--actor", "restored", "--json", "state", "import", input: JSON.generate({eyes: snapshot["eyes"], session: "old-session"}))
    assert status.success?, err
    restored = JSON.parse(File.read(File.join(@root, ".ace-local/wake/restored/state.json")))
    assert_equal snapshot.dig("eyes", "pending"), restored.dig("eyes", "pending")
    out, err, status = invoke("--actor", "restored", "--json", "state", "import", input: "{}")
    assert status.success?, err
    assert_equal restored, JSON.parse(File.read(File.join(@root, ".ace-local/wake/restored/state.json")))
  end

  def test_live_process_binding_and_source_degradation_block_report_processing
    start
    result = call("--target", "pi:one", "delivery", "ready", "--pid", Process.pid.to_s)
    assert_equal Process.pid, result.dig("binding", "pid")
    observe([], {tasks: {status: "degraded", error: "unavailable"}})
    call("eyes", "observe")
    _, error, status = invoke("eyes", "process-reports")
    refute status.success?
    assert_includes error, "degraded"
  end

  def test_full_view_is_bounded_but_json_preserves_backlog_and_filter
    start
    rows = 40.times.map { |i| {key: "%064x" % (i + 1), revision: "b" * 64, id: "e#{i}", type: "task", source_id: "t#{i}"} }
    observe(rows); call("eyes", "observe")
    result = call("eyes", "status")
    assert_equal 40, result["pending"].length
    assert_operator result["text"].lines.length, :<=, 10
    assert_operator result["text"].bytesize, :<=, 2048
    assert_includes result["text"], "omitted"
    assert_includes call("eyes", "status", "t39")["text"], "t39"
  end

  def test_runner_detects_real_file_change_repeat_is_silent_and_competing_runner_refused
    File.write(File.join(@root, "a|b=c.log"), "before")
    call("watch", "add", "file", "--path", "a|b=c.log", "--message", "inspect")
    Open3.popen3(@env, RbConfig.ruby, CLI, "--json", "run", chdir: @root) do |stdin, stdout, stderr, runner|
      Timeout.timeout(5) { sleep 0.01 until state["runner"] }
      # The persisted registration baseline closes the add-to-run attachment gap.
      File.write(File.join(@root, "a|b=c.log"), "after")
      line = Timeout.timeout(6) { stdout.gets }
      refute_nil line
      result = JSON.parse(line)
      assert_equal "watch", result["events"].first["kind"]
      assert_includes result["text"], "after"
      File.write(File.join(@root, "a|b=c.log"), "after")
      refute IO.select([stdout], nil, nil, 0.7), "identical bytes must produce no automatic output"
      _, error, duplicate = invoke("run", "--attached")
      refute duplicate.success?
      assert_includes error, "already has a foreground runner"
      call("watch", "remove", "file")
      File.write(File.join(@root, "a|b=c.log"), "another")
      refute IO.select([stdout], nil, nil, 0.5), "removed watch must not emit"
      Process.kill("TERM", runner.pid)
      assert Timeout.timeout(5) { runner.value }.success?, stderr.read
    ensure
      Process.kill("KILL", runner.pid) if runner&.alive?
    end
    assert_nil state["runner"]
  end

  def test_broken_foreground_output_does_not_confirm_or_discard_work
    call("loop", "add", "timer", "--interval", "0.2", "--message", "tick")
    Open3.popen3(@env, RbConfig.ruby, CLI, "--json", "run", chdir: @root) do |stdin, stdout, stderr, runner|
      stdout.close
      Timeout.timeout(6) { sleep 0.02 until state.dig("targets", "terminal", "status") == "waiting" }
      sleep 0.3
      assert_equal "waiting", state.dig("targets", "terminal", "status")
      refute_empty state.dig("subscriptions", "pending")
      Process.kill("TERM", runner.pid)
      assert Timeout.timeout(5) { runner.value }.success?, stderr.read
    ensure
      Process.kill("KILL", runner.pid) if runner&.alive?
    end
    assert_equal "waiting", state.dig("targets", "terminal", "status")
  end

  def test_attached_runner_exits_on_channel_close_and_real_loop_can_be_cancelled
    call("loop", "add", "timer", "--interval", "0.2", "--message", "tick")
    Open3.popen3(@env, RbConfig.ruby, CLI, "--json", "run", "--attached", chdir: @root) do |stdin, stdout, stderr, runner|
      result = JSON.parse(Timeout.timeout(6) { stdout.gets })
      assert_equal "loop", result["events"].first["kind"]
      call("loop", "remove", "timer")
      stdin.close
      assert Timeout.timeout(5) { runner.value }.success?, stderr.read
    ensure
      Process.kill("KILL", runner.pid) if runner&.alive?
    end
    assert_nil state["runner"]
  end
end
