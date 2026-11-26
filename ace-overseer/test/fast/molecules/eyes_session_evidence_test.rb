# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/overseer/molecules/eyes_session_evidence"
require "fileutils"
require "timeout"
require "open3"

class EyesSessionEvidenceTest < Minitest::Test
  Result = Struct.new(:parsed_json)
  Executor = Struct.new(:pane, :processes) do
    def pane_get(_id) = Result.new({"result" => {"pane" => pane}})
    def pane_process_info(_id) = Result.new({"result" => {"process_info" => {"foreground_processes" => processes}}})
  end
  Identity = Struct.new(:value) do
    def capture(_pid) = value
  end

  def setup
    @dir = Dir.mktmpdir
    @uuid = "01234567-89ab-cdef-0123-456789abcdef"
    @path = File.join(@dir, "2026-01-01_#{@uuid}.jsonl")
    @process = {"pid" => 123, "uid" => Process.uid, "started_at" => "linux:#{@uuid}:12345"}
    @executor = Executor.new({"pane_id" => "w1:p1", "terminal_id" => "term", "agent" => "pi",
      "agent_session" => {"agent" => "pi", "kind" => "path", "value" => @path}}, [{"pid" => 123}])
    @identity = Identity.new(@process)
    @reader = Ace::Overseer::Molecules::EyesSessionEvidence.new(executor: @executor, identity: @identity, clock: -> { 20_000 })
    @records = [
      {"type" => "session", "version" => 3, "id" => @uuid, "cwd" => "/lab/ace"},
      {"id" => "bind", "parentId" => nil, "type" => "custom", "customType" => "ace-wake-eyes-binding", "data" => {
        "ownerCwd" => "/lab/ace", "process" => {"pid" => 123, "startedAt" => @process["started_at"]}}},
      {"id" => "one", "parentId" => "bind", "type" => "message", "timestamp" => "1970-01-01T00:00:10.000Z", "message" => {"role" => "user", "content" => "first"}},
      {"id" => "two", "parentId" => "one", "type" => "message", "message" => {"role" => "assistant", "stopReason" => "stop"}},
      {"id" => "three", "parentId" => "two", "type" => "custom", "customType" => "ace-wake-eyes", "data" => {
        "ownerCwd" => "/lab/ace", "enabled" => true, "retired" => false, "breaker" => nil, "errors" => 0,
        "config" => {"intervalSeconds" => 30, "maxObservationsPerHour" => 120, "timeoutMs" => 60_000},
        "observerEvidence" => {"process" => {"pid" => 123, "startedAt" => @process["started_at"]},
                               "observedAt" => 19_000, "sources" => {"tasks" => "ok"}}
      }}
    ]
    write_session
  end

  def teardown = FileUtils.remove_entry(@dir)

  def write_session
    File.write(@path, @records.map { |record| JSON.generate(record) }.join("\n") + "\n")
  end

  def ready?
    @reader.ready?(pane: "w1:p1", root: @root || "/lab/ace", prompt: "first", required_sources: ["tasks"])
  end

  def test_live_bound_process_and_current_branch_prove_observation
    assert ready?
  end

  def core_state
    @root = @dir
    @records.first["cwd"] = @root
    binding = @records[1]["data"]
    binding["ownerCwd"] = @root
    binding["actor"] = "observer"
    binding["target"] = "pi:session"
    binding["statePath"] = File.join(@root, ".ace-local/wake/observer/state.json")
    FileUtils.mkdir_p(File.dirname(binding["statePath"]), mode: 0o700)
    original = @records.pop.fetch("data")
    data = {"schema" => "ace.wake.actor/v1", "actor" => "observer", "cwd" => @root,
      "eyes" => original.slice("enabled", "retired", "breaker", "errors", "config"),
      "targets" => {"pi:session" => {"process" => @process}},
      "runner" => @process.merge("host" => "runtime-host"),
      "observerEvidence" => {"observedAt" => 19_000, "sources" => {"tasks" => {"status" => "ok"}}}}
    File.write(binding["statePath"], JSON.generate(data), mode: "w", perm: 0o600)
    write_session
    [binding["statePath"], data]
  end

  def test_cli_owned_state_and_bound_live_runner_prove_readiness_without_a_session_snapshot
    core_state
    assert ready?
    refute @records.any? { |entry| entry["customType"] == "ace-wake-eyes" }
  end

  def test_dead_runner_or_degraded_core_evidence_cannot_reuse_a_legacy_snapshot
    path, data = core_state
    data["runner"]["pid"] = 999
    File.write(path, JSON.generate(data))
    refute ready?
    data["runner"] = @process
    data["observerEvidence"]["sources"]["tasks"]["status"] = "degraded"
    File.write(path, JSON.generate(data))
    refute ready?
  end

  # Task 8yp.t.isu: the work-on moment of a binding-only (ace-wake 0.6.0)
  # session. The adapter persists a binding only, so the reader synthesizes
  # the trailing eyes entry from the wake owner's checkpoint while the
  # session's latest turn is still open: a later commission (user message at
  # 15 s) followed by the assistant tool call that runs work-on.
  def active_turn(observed_at: 19_000)
    path, data = core_state
    @records.concat([
      {"id" => "commission", "parentId" => "two", "type" => "message",
       "timestamp" => "1970-01-01T00:00:15.000Z", "message" => {"role" => "user", "content" => "delegate the task"}},
      {"id" => "working", "parentId" => "commission", "type" => "message",
       "timestamp" => "1970-01-01T00:00:16.000Z", "message" => {"role" => "assistant", "stopReason" => "toolUse"}}
    ])
    write_session
    data["observerEvidence"]["observedAt"] = observed_at
    File.write(path, JSON.generate(data))
    [path, data]
  end

  # (a) Ready during the active turn, including a user turn that arrives just
  # after a scheduled observation: `ace_eyes status` and work-on never acquire
  # a fresh observation, so freshness is the cadence + timeoutMs window only.
  def test_binding_only_session_proves_readiness_during_an_active_turn
    path, data = active_turn
    assert ready?
    data["observerEvidence"]["observedAt"] = 14_000
    File.write(path, JSON.generate(data))
    assert ready?
  end

  # (a2) The same branch with a snapshot older than cadence + timeoutMs.
  def test_binding_only_session_refuses_a_stale_checkpoint_during_an_active_turn
    window = 30_000 + 60_000
    path, data = active_turn(observed_at: 20_000 - window)
    assert ready?
    data["observerEvidence"]["observedAt"] = 20_000 - window - 1
    File.write(path, JSON.generate(data))
    refute ready?
  end

  # (b) A session whose only turn is still open has not proven initialization.
  def test_binding_only_session_whose_only_turn_is_in_progress_is_not_ready
    core_state
    @records.delete_at(3)
    @records << {"id" => "working", "parentId" => "one", "type" => "message",
      "timestamp" => "1970-01-01T00:00:11.000Z", "message" => {"role" => "assistant", "stopReason" => "toolUse"}}
    write_session
    refute ready?
    # A wake injected before any completion (8yf.t.fg3 shape) stays unproven.
    @records.insert(2, {"id" => "wake", "parentId" => "one", "type" => "message",
      "timestamp" => "1970-01-01T00:00:10.500Z", "message" => {"role" => "user", "content" => "[ace-eyes] Pending revisions"}})
    @records.last["parentId"] = "wake"
    write_session
    refute ready?
  end

  # (c) An assistant error fails closed, in the active turn or during
  # initialization.
  def test_binding_only_session_refuses_an_assistant_error_in_the_active_turn
    core_state
    @records.concat([
      {"id" => "commission", "parentId" => "two", "type" => "message",
       "timestamp" => "1970-01-01T00:00:15.000Z", "message" => {"role" => "user", "content" => "delegate the task"}},
      {"id" => "failed", "parentId" => "commission", "type" => "message",
       "timestamp" => "1970-01-01T00:00:16.000Z", "message" => {"role" => "assistant", "stopReason" => "error"}},
      {"id" => "working", "parentId" => "failed", "type" => "message",
       "timestamp" => "1970-01-01T00:00:17.000Z", "message" => {"role" => "assistant", "stopReason" => "toolUse"}}
    ])
    write_session
    refute ready?
    @records[3]["message"]["stopReason"] = "error"
    @records.delete_at(4)
    @records.delete_at(4)
    @records.last["parentId"] = "two"
    write_session
    refute ready?
  end

  # (d) Degraded evidence, a dead runner or a foreign binding stay refused.
  def test_binding_only_session_refuses_a_degraded_or_unbound_checkpoint_during_an_active_turn
    path, data = active_turn
    data["observerEvidence"]["sources"]["tasks"]["status"] = "degraded"
    File.write(path, JSON.generate(data))
    refute ready?
    data["observerEvidence"]["sources"]["tasks"]["status"] = "ok"
    data["runner"]["pid"] = 999
    File.write(path, JSON.generate(data))
    refute ready?
    data["runner"] = @process
    data["targets"]["pi:session"]["process"] = @process.merge("started_at" => "linux:#{@uuid}:999")
    File.write(path, JSON.generate(data))
    refute ready?
  end

  # (e) Legacy sessions keep the completed-turn rule for persisted rows: a
  # row after the completed turn proves readiness mid-turn; a persisted row
  # reached without a completed turn after the latest user turn never does.
  def test_persisted_rows_keep_the_completed_turn_rule_during_an_active_turn
    snapshot = @records.pop
    @records.concat([
      snapshot,
      {"id" => "commission", "parentId" => "three", "type" => "message",
       "timestamp" => "1970-01-01T00:00:15.000Z", "message" => {"role" => "user", "content" => "delegate the task"}},
      {"id" => "working", "parentId" => "commission", "type" => "message",
       "timestamp" => "1970-01-01T00:00:16.000Z", "message" => {"role" => "assistant", "stopReason" => "toolUse"}}
    ])
    write_session
    assert ready?
    @records.delete_at(3)
    @records[3]["parentId"] = "one"
    write_session
    refute ready?
  end

  def test_incomplete_new_binding_cannot_fall_back_to_an_old_healthy_session_snapshot
    legacy = Marshal.load(Marshal.dump(@records.last))
    core_state
    @records[1]["data"].delete("statePath")
    legacy["parentId"] = @records.last.fetch("id")
    legacy["data"]["ownerCwd"] = @root
    @records << legacy
    write_session
    refute ready?
  end

  def test_core_binding_refuses_foreign_path_process_and_public_state
    path, data = core_state
    @records[1]["data"]["statePath"] = "/another/project/state.json"; write_session
    refute ready?
    @records[1]["data"]["statePath"] = path; write_session
    data["targets"]["pi:session"]["process"] = @process.merge("started_at" => "linux:#{@uuid}:999")
    File.write(path, JSON.generate(data)); refute ready?
    data["targets"]["pi:session"]["process"] = @process
    File.write(path, JSON.generate(data)); File.chmod(0o644, path)
    refute ready?
  end

  def test_long_running_session_over_64_mib_keeps_readiness_without_retaining_tool_output
    File.open(@path, "w") do |file|
      file.puts(JSON.generate(@records.first))
      parent = nil
      65.times do |i|
        id = "large-#{i}"
        file.puts(JSON.generate({"id" => id, "parentId" => parent, "type" => "message",
          "message" => {"role" => "toolResult", "content" => "x" * (1024 * 1024)}}))
        parent = id
      end
      @records[1]["parentId"] = parent
      @records.drop(1).each { |entry| file.puts(JSON.generate(entry)) }
    end
    assert_operator File.size(@path), :>, 64 * 1024 * 1024
    assert ready?
    File.open(@path) do |file|
      _, branch = @reader.send(:branch_for, file, "first")
      assert_operator JSON.generate(branch).bytesize, :<, 20_000
    end
    @executor.processes = []
    refute ready?
  end

  def test_rejects_truncated_or_non_object_trailing_records
    ["null\n", "[]\n", '{"id":"partial"}'].each do |tail|
      write_session
      File.open(@path, "a") { |file| file.write(tail) }
      refute ready?
    end
  end

  def test_actual_local_process_birth_matches_wake_and_proves_readiness
    skip "exact birth unsupported on this host" unless RUBY_PLATFORM.match?(/linux|darwin/)
    script = 'require "json"; require "ace/runtime/molecules/process_identity"; p = Ace::Runtime::Molecules::ProcessIdentity.new.capture(Process.pid); puts JSON.generate({pid: p.fetch("pid"), startedAt: p.fetch("started_at")}); STDOUT.flush; sleep 60'
    Open3.popen3(RbConfig.ruby, "-e", script) do |stdin, stdout, stderr, thread|
      stdin.close
      line = Timeout.timeout(5) { stdout.gets }
      refute_nil line, (line.nil? ? stderr.read : "")
      emitted = JSON.parse(line)
      native = Ace::Overseer::Molecules::EyesSessionEvidence::NativeIdentity.new
      observed = native.capture(thread.pid)
      refute_nil observed
      assert_equal({"pid" => observed.fetch("pid"), "startedAt" => observed.fetch("started_at")}, emitted)
      @executor.processes = [{"pid" => thread.pid}]
      @records[1]["data"]["process"] = emitted
      @records.last["data"]["observerEvidence"]["process"] = emitted
      write_session
      @reader = Ace::Overseer::Molecules::EyesSessionEvidence.new(executor: @executor, clock: -> { 20_000 })
      assert ready?
      Process.kill("TERM", thread.pid)
      thread.value
      refute ready?
    ensure
      begin
        Process.kill("TERM", thread.pid) if thread&.alive?
      rescue Errno::ESRCH
        nil
      end
    end
  end

  def test_injected_descriptor_keeps_validation_and_never_falls_back_to_path_open
    opened = File.open(@path, File::RDONLY)
    requested = []
    @reader = Ace::Overseer::Molecules::EyesSessionEvidence.new(executor: @executor,
      identity: @identity, clock: -> { 20_000 }, file_opener: ->(path) { requested << path; opened.dup })
    assert ready?
    assert_equal [@path], requested
    refute opened.closed?
    @identity.value = @process.merge("started_at" => "linux:#{@uuid}:999")
    refute ready?
    @identity.value = @process
    @reader = Ace::Overseer::Molecules::EyesSessionEvidence.new(executor: @executor,
      identity: @identity, file_opener: ->(_) { raise Errno::EACCES })
    refute ready?
  ensure
    opened&.close
  end

  def test_rejects_replaced_process_or_missing_foreground_agent
    @identity.value = @process.merge("started_at" => "linux:#{@uuid}:999")
    refute ready?
    @identity.value = @process
    @executor.processes = []
    refute ready?
  end

  def test_ignores_evidence_on_a_previous_branch
    @records << {"id" => "other", "parentId" => "one", "type" => "message", "message" => {"role" => "assistant", "stopReason" => "stop"}}
    write_session
    refute ready?
  end

  def test_rejects_invalid_session_or_foreign_terminal
    @records[0]["id"] = "different"
    write_session
    refute ready?
    @records[0]["id"] = @uuid
    write_session
    @executor.pane["agent"] = "codex"
    refute ready?
  end

  def test_rejects_symlinks_and_fifos_without_waiting_for_a_writer
    original = @path + ".real"
    File.rename(@path, original)
    File.symlink(original, @path)
    refute ready?
    File.unlink(@path)
    assert system("mkfifo", @path)
    Timeout.timeout(2) { refute ready? }
  end
end
