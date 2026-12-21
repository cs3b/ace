# frozen_string_literal: true
require_relative "../../test_helper"
require "ace/overseer/molecules/coworker_launcher"

class CoworkerLauncherTest < AceOverseerTestCase
  include Ace::TestSupport::ConfigHelpers

  Result = Struct.new(:parsed_json)
  Session = {"agent" => "pi", "kind" => "id", "value" => "12345678-1234-1234-1234-123456789abc"}.freeze

  class Executor
    attr_reader :starts, :prompts, :closes, :envs
    attr_accessor :session, :prompt_failure, :cwd, :interactive_ready, :agent_status, :name, :dead, :terminal_id

    def initialize
      @starts, @prompts, @closes, @envs = [], [], [], []
      @session = Session.dup
      @interactive_ready = true
      @agent_status = "idle"
      @name = "coworker-assignment-1"
      @terminal_id = "term_123"
    end

    def pane_current
      Result.new({"workspace_id" => "w1"})
    end

    def tab_create(**_)
      Result.new({"pane_id" => "w1:p1"})
    end

    def agent_start(**values)
      @name = values.fetch(:name)
      @starts << values
      @dead = false
      raise "environment file missing at launch" unless File.file?(values.fetch(:env_file))
      @envs << JSON.parse(File.read(values.fetch(:env_file)))
    end

    def pane_get(pane)
      raise Ace::Herdr::PaneNotFoundError, "gone" unless @closes.empty?
      Result.new({"result" => {"pane" => {"pane_id" => pane, "terminal_id" => terminal_id,
        "agent" => (dead ? nil : "pi"), "agent_session" => (dead ? nil : session), "cwd" => cwd}}})
    end

    def agent_list
      Result.new({"result" => {"agents" => []}})
    end

    def pane_process_info(pane)
      Result.new({"result" => {"process_info" => {"pane_id" => pane, "shell_pid" => 42,
        "foreground_process_group_id" => 42, "foreground_processes" => [{"pid" => 42}],
        "guarded_prompt" => true, "guarded_input_drain" => true,
        "guarded_prompt_origin" => {"terminal_id" => terminal_id}}}})
    end

    def agent_get(pane)
      raise Ace::Herdr::AgentNotFoundError, "exited" if dead
      row = pane_get(pane.start_with?("coworker-") ? "w1:p1" : pane).parsed_json.dig("result", "pane")
      Result.new({"result" => {"agent" => row.merge("interactive_ready" => interactive_ready, "name" => name, "agent_status" => agent_status)}})
    end

    def agent_prompt(**values)
      @prompts << values
      raise Ace::Herdr::ExecutorTimeoutError, "uncertain prompt" if prompt_failure
    end

    def pane_close(pane)
      @closes << pane
    end
  end

  # Mirrors SessionEnvironment's seam: the resolved launch model is handed
  # to the policy `verify` before a credential directory exists, and the
  # development-branch arguments carry no model (the launcher adds the
  # policy model).
  class Environment
    attr_accessor :failure, :variables, :launch_model, :verified
    attr_reader :directory

    def initialize
      @launch_model = {provider: "zai", model: "glm-5.4"}
    end

    def with_environment(role:, verify: nil, **_)
      raise Ace::Overseer::Error, "credentials missing" if failure
      verify&.call(**@launch_model)
      @verified = [@launch_model, role]
      @directory = Dir.mktmpdir("ace-session-")
      File.write(File.join(@directory, "auth.json"), "{}")
      Tempfile.create(["launch-env", ".json"]) do |file|
        file.write(JSON.generate((variables || {}).merge("PI_CODING_AGENT_DIR" => directory))); file.flush
        yield file.path, directory, []
      end
    end
  end

  # Real ordinary child behind the native API seam, without starting Herdr,
  # Pi or a model provider. The child owns its session and report evidence.
  class ProcessExecutor < Executor
    attr_reader :pid, :record

    def tab_create(**values)
      @worktree = values.fetch(:cwd)
      super
    end

    def agent_start(**values)
      super
      environment = JSON.parse(File.read(values.fetch(:env_file)))
      directory = environment.fetch("PI_CODING_AGENT_DIR")
      ready = File.join(directory, "ready.json")
      input, @writer = IO.pipe
      script = <<~'RUBY'
        require "json"
        require "securerandom"
        directory = ENV.fetch("PI_CODING_AGENT_DIR")
        session = File.join(directory, "session_#{SecureRandom.uuid}.jsonl")
        record = {"pid" => Process.pid, "cwd" => Dir.pwd, "toolchain" => ENV["ACE_TOOLCHAIN"],
          "role_value" => ENV["ACE_TEST_ROLE_VALUE"], "ambient" => ENV["ACE_TEST_AMBIENT_SECRET"],
          "session" => session}
        File.write(session, JSON.generate(record) + "\n")
        File.write(File.join(directory, "ready.tmp"), JSON.generate(record))
        File.rename(File.join(directory, "ready.tmp"), File.join(directory, "ready.json"))
        if STDIN.gets
          File.write(File.join(directory, "report.tmp"), JSON.generate(
            "assignment" => ENV.fetch("ACE_TEST_ASSIGNMENT"), "pid" => Process.pid, "session" => session))
          File.rename(File.join(directory, "report.tmp"), File.join(directory, "report.json"))
          STDIN.read
        end
      RUBY
      @pid = Process.spawn(environment, RbConfig.ruby, "-e", script, unsetenv_others: true,
        chdir: @worktree, in: input, out: File::NULL, err: File::NULL)
      input.close
      Timeout.timeout(5) { sleep 0.01 until File.file?(ready) }
      @record = JSON.parse(File.read(ready))
      @session = {"agent" => "pi", "kind" => "path", "value" => @record.fetch("session")}
    end

    def agent_prompt(**values)
      super
      @writer.puts(values.fetch(:text))
      @writer.flush
    end

    def pane_close(pane)
      stop
      super
    end

    def stop
      @writer&.close unless @writer&.closed?
      return unless @pid
      Process.kill("TERM", @pid)
      Timeout.timeout(5) { Process.wait(@pid) }
    rescue Errno::ESRCH, Errno::ECHILD
      nil
    ensure
      @pid = nil
    end
  end

  def setup
    super
    @root = Dir.mktmpdir("coworker-launch")
    @path = File.join(@root, Ace::Coworker::Organisms::StartConfigWriter::PREPARE_DIR, "worker.yml")
    FileUtils.mkdir_p(File.dirname(@path))
    @config = Ace::Coworker::Models::Config.new(role: "worker", task: "8xg.t.abc", assignment: "assignment-1",
      instructions: "wfi://coworker/worker", start_prompt: "Work on the task", overseer: "overseer", source_path: @path)
    File.write(@path, YAML.safe_dump(@config.to_h))
    @state = Struct.new(:state, :progress, :recovery).new("paused", "0/1", false)
    @brief = Ace::Coworker::Models::Brief.new(config: @config, instructions_source: "/packaged/worker.md",
      task_path: "/task.s.md", assignment_snapshot: @state, project_root: @root)
    @executor = Executor.new
    @executor.cwd = @root
    @environment = Environment.new
  end

  def teardown
    FileUtils.remove_entry(@root)
    FileUtils.remove_entry(@retained_directory) if @retained_directory && File.directory?(@retained_directory)
    FileUtils.remove_entry(@environment.directory) if @environment.directory && File.directory?(@environment.directory)
    super
  end

  # The project executor double reports an ID without a private reservation.
  # Installed cases explicitly select the supervised session contract.
  def launcher(env: {"ACE_TOOLCHAIN" => "auto"}, environment: @environment, **kwargs)
    Ace::Overseer::Molecules::CoworkerLauncher.new(executor: @executor, environment: environment, env: env,
      brief_factory: ->(*) { @brief }, readiness: -> { true },
      policy_loader: ->(root) { compliant_policy(root) }, **kwargs)
  end

  # The launcher runs in the test process where the configuration cascade is
  # in test mode; a compliant policy is built directly from a compliant llm
  # document so the existing launch/resume tests exercise the real policy
  # logic (argument supply, launch-model verification) without a filesystem.
  def compliant_policy(root)
    Ace::LLM::Molecules::ModelPolicy.new(config: Ace::Support::Config::Models::Config.new(COMPLIANT_LLM, source: "#{root}/.ace/llm/config.yml"), root: root)
  end

  # The compliant worktree policy is the project's own versioned file
  # (.ace/llm/config.yml): every shipped role overridden to the single policy
  # model, Pi the only active provider, no fallback, inline planning. Stale
  # variants deep-copy and edit it.
  COMPLIANT_LLM = YAML.safe_load_file(File.expand_path("../../../../.ace/llm/config.yml", __dir__), aliases: true).freeze

  # The real loader reading a worktree's own versioned policy file through
  # the cascade (configuration test mode off, fixture home without a user tier).
  def real_policy_launcher(env: {"ACE_TOOLCHAIN" => "auto"}, **kwargs)
    Ace::Overseer::Molecules::CoworkerLauncher.new(executor: @executor, environment: @environment, env: env,
      brief_factory: ->(*) { @brief }, readiness: -> { true }, **kwargs)
  end

  def write_worktree_policy(llm = COMPLIANT_LLM)
    directory = File.join(@root, ".ace", "llm")
    FileUtils.mkdir_p(directory)
    File.write(File.join(directory, "config.yml"), llm.to_yaml(aliases: true))
  end

  def remove_worktree_policy
    FileUtils.rm_rf(File.join(@root, ".ace"))
  end

  def with_worktree_policy(llm = COMPLIANT_LLM)
    write_worktree_policy(llm)
    with_real_config do
      with_fixture_home do
        yield
      end
    end
  end

  def with_fixture_home
    original = ENV["HOME"]
    ENV["HOME"] = Dir.mktmpdir("coworker-launch-home-")
    yield
  ensure
    FileUtils.remove_entry(ENV["HOME"]) if ENV["HOME"] && File.directory?(ENV["HOME"])
    ENV["HOME"] = original
  end

  def launch(worker = launcher, recovery: false)
    worker.call(worktree_path: @root, config_path: @path, recovery: recovery)
  end

  def refused_launch
    @executor.dead = true
    @executor.define_singleton_method(:agent_start) do |**values|
      unless @refused
        @refused = true
        raise Ace::Herdr::ExecutorUnavailableError, "extensions unavailable"
      end
      super(**values)
    end
    @executor.define_singleton_method(:tab_create) do |**values|
      @closes.clear
      super(**values)
    end
    @executor.define_singleton_method(:pane_get) do |pane|
      result = super(pane)
      row = result.parsed_json.dig("result", "pane")
      row.delete("agent") if dead
      row.delete("agent_session") if dead
      result
    end
    @executor.define_singleton_method(:tab_list) do
      Result.new({"result" => {"tabs" => [{"label" => name, "tab_id" => "w1:t1"}]}})
    end
    @executor.define_singleton_method(:pane_list) do
      Result.new({"result" => {"panes" => [pane_get("w1:p1").parsed_json.dig("result", "pane").merge("tab_id" => "w1:t1")]}})
    end
    @executor.define_singleton_method(:pane_process_info) do |pane|
      Result.new({"result" => {"process_info" => {"pane_id" => pane, "shell_pid" => 123,
        "foreground_process_group_id" => 123, "foreground_processes" => [{"pid" => 123}]}}})
    end
    assert_raises(Ace::Overseer::Error) { launch }
    @retained_directory = @environment.directory
    identity = Object.new
    identity.define_singleton_method(:capture) { |_| {"pid" => 123, "started_at" => "birth", "uid" => 1, "host" => "test"} }
    identity.define_singleton_method(:generation_status) { |_| {"liveness" => "ended"} }
    executor = @executor
    identity.define_singleton_method(:session_members) { |_| executor.closes.empty? ? [123] : [] }
    identity
  end

  def test_refused_launch_retires_shell_and_retries_same_assignment_once
    identity = refused_launch
    result = launch(launcher(process_identity: identity))
    assert_equal "running", result["state"]
    assert_equal "assignment-1", result["assignment"]
    assert_equal 1, @executor.starts.length
    assert_equal 1, @executor.prompts.length
    assert launch.fetch("reused")
    assert_equal 1, @executor.starts.length
  end

  def test_closed_pane_with_live_process_does_not_restart
    identity = refused_launch
    identity.define_singleton_method(:generation_status) { |_| {"liveness" => "live"} }
    assert_raises(Ace::Overseer::Error) { launch(launcher(process_identity: identity)) }
    assert_empty @executor.starts
    assert YAML.safe_load_file(@path).dig("execution", "unstarted_retirement", "process_identity")
    identity.define_singleton_method(:generation_status) { |_| {"liveness" => "ended"} }
    assert_equal "running", launch(launcher(process_identity: identity))["state"]
    assert_equal 1, @executor.starts.length
  end

  def test_closed_shell_with_surviving_session_child_does_not_restart
    identity = refused_launch
    executor = @executor
    identity.define_singleton_method(:session_members) { |_| executor.closes.empty? ? [123, 456] : [456] }
    assert_raises(Ace::Overseer::Error) { launch(launcher(process_identity: identity)) }
    assert_empty @executor.starts
    assert YAML.safe_load_file(@path).dig("execution", "unstarted_retirement")
    identity.define_singleton_method(:session_members) { |_| [] }
    assert_equal "running", launch(launcher(process_identity: identity))["state"]
  end

  def test_lost_orphan_close_reply_is_reconciled_before_relaunch
    identity = refused_launch
    @executor.define_singleton_method(:pane_close) do |pane|
      super(pane)
      raise Ace::Herdr::ExecutorTimeoutError, "close reply lost"
    end
    assert_raises(Ace::Overseer::Error) { launch(launcher(process_identity: identity)) }
    assert_empty @executor.starts
    assert_equal "running", launch(launcher(process_identity: identity))["state"]
    assert_equal 1, @executor.starts.length
  end

  def test_unstarted_recovery_rejects_session_evidence_or_ambiguous_panels
    identity = refused_launch
    FileUtils.mkdir_p(File.join(@retained_directory, "sessions"))
    transcript = File.join(@retained_directory, "sessions", "existing.jsonl")
    File.write(transcript, "{}\n")
    assert_raises(Ace::Overseer::Error) { launch(launcher(process_identity: identity)) }
    assert_empty @executor.closes
    File.unlink(transcript)
    @executor.define_singleton_method(:tab_list) do
      Result.new({"result" => {"tabs" => [{"label" => name, "tab_id" => "w1:t1"}, {"label" => name, "tab_id" => "w1:t2"}]}})
    end
    assert_raises(Ace::Overseer::Error) { launch(launcher(process_identity: identity)) }
    assert_empty @executor.starts
    assert_empty @executor.closes
  end

  def test_dead_worker_resumes_same_assignment_and_transcript_in_same_terminal
    launch
    original_directory = @environment.directory
    transcript = File.join(original_directory, "sessions", "project", "2026-11-11_#{Session.fetch('value')}.jsonl")
    FileUtils.mkdir_p(File.dirname(transcript))
    File.write(transcript, JSON.generate("type" => "session", "id" => Session.fetch("value"), "cwd" => @root) + "\n")
    @state.state = "running"
    @executor.session = Session.merge("kind" => "path", "value" => transcript)
    @executor.dead = true
    result = launch
    assert_equal "running", result.fetch("state")
    assert_equal 2, @executor.starts.length
    assert_equal "w1:p1", @executor.starts.last.fetch(:pane)
    assert_includes @executor.starts.last.fetch(:args), transcript
    assert_equal Session, result.fetch("agent_session")
    assert_equal "assignment-1", result.fetch("assignment")
    assert_match(/continu/i, @executor.prompts.last.fetch(:text))
    refute File.exist?(File.join(original_directory, "auth.json"))
    assert File.file?(transcript)
    launch
    assert_equal 2, @executor.starts.length
    assert_equal 2, @executor.prompts.length
  ensure
    FileUtils.remove_entry(original_directory) if original_directory && File.directory?(original_directory)
  end

  def interrupted_worker
    launch
    directory = @environment.directory
    @retained_directory = directory
    transcript = File.join(directory, "sessions", "project", "2026-11-11_#{Session.fetch('value')}.jsonl")
    FileUtils.mkdir_p(File.dirname(transcript))
    File.write(transcript, JSON.generate("type" => "session", "id" => Session.fetch("value"), "cwd" => @root) + "\n")
    @state.state = "running"
    @executor.dead = true
    @executor.session = Session.merge("kind" => "path", "value" => transcript)
    transcript
  end

  def retained_name
    interrupted_worker
    row = @executor.pane_get("w1:p1").parsed_json.dig("result", "pane").compact.merge(
      "name" => @executor.name, "agent_status" => "idle", "interactive_ready" => true)
    @executor.define_singleton_method(:agent_get) do |pane|
      dead ? Result.new({"result" => {"agent" => row}}) : super(pane)
    end
    @executor.define_singleton_method(:agent_list) { Result.new({"result" => {"agents" => [row]}}) }
    row
  end

  def test_retained_native_name_is_replaced_only_after_shell_and_inventory_proof
    row = retained_name
    original = row.fetch("name")
    row["name"] = "foreign"
    assert_raises(Ace::Overseer::Error) { launch }
    row["name"] = original
    @executor.define_singleton_method(:pane_process_info) { |_| Result.new({}) }
    assert_raises(Ace::Overseer::Error) { launch }
    @executor.singleton_class.remove_method(:pane_process_info)
    live = row.merge("name" => "other", "agent" => "pi", "agent_session" => Session, "pane_id" => "w1:p2")
    @executor.define_singleton_method(:agent_list) { Result.new({"result" => {"agents" => [row, live]}}) }
    assert_raises(Ace::Overseer::Error) { launch }
    assert_equal 1, @executor.starts.size
    @executor.define_singleton_method(:agent_list) { Result.new({"result" => {"agents" => [row]}}) }
    resumed = launch
    assert_equal original, resumed.fetch("previous_agent")
    refute_equal original, resumed.fetch("agent")
    assert_equal @executor.name, YAML.safe_load_file(@path).dig("execution", "agent")
    assert_equal Session, resumed.fetch("agent_session")
    launch
    assert_equal 2, @executor.starts.size
  end

  def test_lost_resume_reply_requires_exact_saved_process_and_session
    retained_name
    @executor.define_singleton_method(:agent_start) do |**args|
      super(**args)
      raise Ace::Herdr::ExecutorTimeoutError, "reply lost"
    end
    assert_raises(Ace::Overseer::Error) { launch }
    saved = YAML.safe_load_file(@path).fetch("execution")
    assert_equal "resuming", saved["state"]
    assert_equal @executor.name, saved["agent"]
    @executor.name = saved["previous_agent"]
    assert_raises(Ace::Overseer::Error) { launch }
    @executor.name = saved["agent"]
    @executor.terminal_id = "another"
    assert_raises(Ace::Overseer::Error) { launch }
    @executor.terminal_id = saved["terminal_id"]
    @executor.session = Session.merge("value" => "f2345678-1234-1234-1234-123456789abc")
    assert_raises(Ace::Overseer::Error) { launch }
    @executor.session = Session.merge("kind" => "path", "value" => saved["resume_transcript"])
    assert launch["resumed"]
    assert_equal 2, @executor.starts.size
    assert_equal 2, @executor.prompts.size
  end

  def test_wrong_transcript_with_same_uuid_cannot_continue
    interrupted_worker
    @executor.session = Session.merge("kind" => "path", "value" => "/elsewhere/other_#{Session.fetch('value')}.jsonl")
    2.times { assert_raises(Ace::Overseer::Error) { launch } }
    assert_equal 2, @executor.starts.size
    assert_equal 1, @executor.prompts.size
  end

  def test_saved_path_checked_before_adoption_or_restart
    path = interrupted_worker
    document = YAML.safe_load_file(@path)
    document.fetch("execution").merge!("state" => "started", "session_path" => path)
    File.write(@path, YAML.safe_dump(document))
    other = File.join(File.dirname(path), "other_#{Session.fetch('value')}.jsonl")
    File.rename(path, other)
    @state.state = "paused"
    @executor.dead = false
    @executor.session = Session.merge("kind" => "path", "value" => other)
    assert_raises(Ace::Overseer::Error) { launch }
    assert_equal path, YAML.safe_load_file(@path).dig("execution", "session_path")
    document.fetch("execution")["state"] = "running"
    File.write(@path, YAML.safe_dump(document))
    @state.state = "running"
    @executor.dead = true
    assert_raises(Ace::Overseer::Error) { launch }
    assert_equal 1, @executor.starts.size
    assert_equal 1, @executor.prompts.size
  end

  def test_unrelated_native_history_needs_both_distinct_identity_and_proven_absence
    retained = retained_name
    other = Session.merge("kind" => "path", "value" => "/elsewhere/test_f2345678-1234-1234-1234-123456789abc.jsonl")
    history = Array.new(12) do |index|
      {"agent_status" => "unknown", "agent_session" => other, "name" => "old-#{index}", "cwd" => "/different",
       "pane_id" => "w2:p#{index}", "terminal_id" => "old_#{index}"}
    end
    @executor.define_singleton_method(:agent_list) { Result.new({"result" => {"agents" => [retained, *history]}}) }
    assert_raises(Ace::Overseer::Error) { launch }
    @executor.define_singleton_method(:pane_process_info) do |pane|
      raise Ace::Herdr::PaneNotFoundError, "gone" if pane.start_with?("w2:")
      super(pane)
    end
    row = history.first
    original = row.dup
    [{"name" => retained["name"]}, {"cwd" => @root}, {"terminal_id" => "term_123"},
      {"agent_session" => @executor.session}, {"agent_session" => nil}, {"interactive_ready" => true}].each do |change|
      row.replace(original.merge(change))
      assert_raises(Ace::Overseer::Error) { launch }
    end
    row.replace(original)
    assert_equal 1, @executor.starts.size
    assert launch["resumed"]
    assert_empty @executor.closes
  end

  def test_installed_retry_rejects_project_session_without_private_launch_record
    launch
    env = {"ACE_TOOLCHAIN" => "installed"}
    installed = Ace::Overseer::Molecules::SessionEnvironment.new(env: env)
    error = assert_raises(Ace::Overseer::Error) { launch(launcher(env: env, environment: installed)) }
    assert_equal "configured credential source is unavailable or invalid", error.message
    assert_equal 1, @executor.starts.size
    assert_equal 1, @executor.prompts.size
  end

  def test_installed_first_start_cannot_prompt_foreign_private_path
    @executor.session = Session.merge("kind" => "path", "value" => "/elsewhere/f_#{Session.fetch('value')}.jsonl")
    assert_raises(Ace::Overseer::Error) { launch(launcher(env: {"ACE_TOOLCHAIN" => "installed"})) }
    assert_empty @executor.prompts
    refute YAML.safe_load_file(@path).fetch("execution").key?("session_path")
  end

  def test_installed_private_path_must_match_supervisor_reservation
    @executor.define_singleton_method(:agent_start) do |**args|
      super(**args)
      directory = JSON.parse(File.read(args.fetch(:env_file))).fetch("PI_CODING_AGENT_DIR")
      approved = File.join(directory, "sessions", "owner", "time_#{Session.fetch('value')}.jsonl")
      File.write(File.join(directory, "session.json"), JSON.generate("file" => approved), perm: 0o600)
      self.session = Session.merge("kind" => "path", "value" => approved.sub("time_", "other_"))
    end
    assert_raises(Ace::Overseer::Error) { launch(launcher(env: {"ACE_TOOLCHAIN" => "installed"})) }
    assert_empty @executor.prompts
  end

  %w[id cwd].each do |field|
    %w[first resume replacement].each do |phase|
      define_method("test_#{phase}_refuses_changed_session_header_#{field}_before_prompt") do
        interrupted_worker if phase == "resume"
        replaced_resume_terminal if phase == "replacement"
        root = @root
        @executor.define_singleton_method(:agent_start) do |**args|
          super(**args)
          directory = JSON.parse(File.read(args.fetch(:env_file))).fetch("PI_CODING_AGENT_DIR")
          if phase == "first"
            path = File.join(directory, "sessions", "owner", "time_#{Session.fetch('value')}.jsonl")
            FileUtils.mkdir_p(File.dirname(path))
            File.write(File.join(directory, "session.json"), JSON.generate("file" => path), perm: 0o600)
            File.write(File.join(directory, "launch.json"), JSON.generate("root" => root), perm: 0o600)
            self.session = Session.merge("kind" => "path", "value" => path)
          else
            path = session.fetch("value")
          end
          header = {"type" => "session", "version" => 3, "id" => Session.fetch("value"), "cwd" => root}
          header[field] = field == "id" ? "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" : "/other"
          File.write(path, JSON.generate(header) + "\n", perm: 0o600)
        end
        count = @executor.prompts.size
        assert_raises(Ace::Overseer::Error) do
          phase == "first" ? launch(launcher(env: {"ACE_TOOLCHAIN" => "installed"})) : launch
        end
        assert_equal count, @executor.prompts.size
      end
    end
  end

  def test_first_start_requires_ready_owner_before_prompt
    @executor.interactive_ready = false
    assert_raises(Ace::Overseer::Error) { launch }
    assert_empty @executor.prompts
    assert_equal "started", YAML.safe_load_file(@path).dig("execution", "state")
  end

  def test_terminal_replacement_does_not_clear_uncertain_native_start
    interrupted_worker
    @executor.define_singleton_method(:agent_start) do |**args|
      super(**args)
      self.dead = true
      raise Ace::Herdr::ExecutorTimeoutError, "pending"
    end
    assert_raises(Ace::Overseer::Error) { launch }
    @executor.terminal_id = "handoff-terminal"
    @executor.singleton_class.remove_method(:agent_start)
    assert_raises(Ace::Overseer::Error) { launch }
    assert_equal 2, @executor.starts.size
    assert_equal 1, @executor.prompts.size
  end

  def test_terminal_replacement_refuses_pending_native_launch
    replaced_resume_terminal
    @executor.define_singleton_method(:pane_get) do |pane|
      result = super(pane)
      result.parsed_json.dig("result", "pane")["launch_pending"] = true
      result
    end
    assert_raises(Ace::Overseer::Error) { launch }
    assert_equal 2, @executor.starts.size
    assert_equal 1, @executor.prompts.size
  end

  def test_timeout_without_native_reply_cannot_repeat_pending_start_even_on_empty_shell
    interrupted_worker
    @executor.define_singleton_method(:agent_start) do |**args|
      super(**args)
      self.dead = true
      raise Ace::Herdr::ExecutorTimeoutError, "pending"
    end
    2.times { assert_raises(Ace::Overseer::Error) { launch } }
    assert_equal 2, @executor.starts.size
    assert_equal 1, @executor.prompts.size
  end

  def test_timeout_leaving_old_name_cannot_repeat_pending_start
    retained_name
    @executor.define_singleton_method(:agent_start) do |**args|
      super(**args)
      self.dead = true
      raise Ace::Herdr::ExecutorTimeoutError, "pending"
    end
    2.times { assert_raises(Ace::Overseer::Error) { launch } }
    assert_equal 2, @executor.starts.size
    assert_equal "resuming", YAML.safe_load_file(@path).dig("execution", "state")
    assert_equal 1, @executor.prompts.size
  end

  def test_uncertain_resume_start_adopts_same_live_session_without_second_start
    interrupted_worker
    @executor.define_singleton_method(:agent_start) do |**args|
      super(**args)
      raise Ace::Herdr::ExecutorTimeoutError, "reply lost"
    end
    assert_raises(Ace::Overseer::Error) { launch }
    assert_equal "resuming", YAML.safe_load_file(@path).dig("execution", "state")
    assert_equal "running", launch.fetch("state")
    assert_equal 2, @executor.starts.length
    assert_equal 2, @executor.prompts.length
  end

  def failed_resume_start
    interrupted_worker
    @executor.define_singleton_method(:agent_start) do |**args|
      super(**args)
      self.dead = true
    end
    assert_raises(Ace::Overseer::Error) { launch(launcher(identity_timeout: 0)) }
    @executor.singleton_class.remove_method(:agent_start)
    info = {"pane_id" => "w1:p1", "shell_pid" => 42, "foreground_process_group_id" => 42,
      "foreground_processes" => [{"pid" => 42}], "guarded_prompt" => true,
      "guarded_input_drain" => true, "guarded_prompt_origin" => {"terminal_id" => "term_123"}}
    @executor.define_singleton_method(:pane_process_info) { |_| Result.new({"result" => {"process_info" => info}}) }
    info
  end

  def test_failed_resume_retries_same_assignment_after_positive_shell_proof
    failed_resume_start
    assert_equal "running", launch.fetch("state")
    assert_equal 3, @executor.starts.size
    assert_equal 2, @executor.prompts.size
    assert_equal Session, YAML.safe_load_file(@path).dig("execution", "agent_session")
    launch
    assert_equal 3, @executor.starts.size
  end

  def test_failed_resume_does_not_retry_without_positive_shell_proof
    info = failed_resume_start
    original = Marshal.load(Marshal.dump(info))
    [
      {"foreground_processes" => []},
      {"foreground_processes" => [{"pid" => 42}, {"pid" => 43}]},
      {"foreground_process_group_id" => 43},
      {"shell_pid" => nil},
      {"guarded_prompt" => false},
      {"guarded_input_drain" => false},
      {"guarded_prompt_origin" => {"terminal_id" => "foreign"}},
      {"pane_id" => "w1:p9"}
    ].each do |change|
      info.replace(original.merge(change))
      assert_raises(Ace::Overseer::Error) { launch }
      assert_equal 2, @executor.starts.size
    end
    @executor.define_singleton_method(:pane_process_info) { |_| raise Ace::Herdr::ExecutorTimeoutError, "unreachable" }
    assert_raises(Ace::Overseer::Error) { launch }
    assert_equal 2, @executor.starts.size
  end

  def replaced_resume_terminal
    info = failed_resume_start
    @executor.terminal_id = "handoff-terminal"
    @executor.define_singleton_method(:agent_list) { Result.new({"result" => {"agents" => []}}) }
    @executor.define_singleton_method(:tab_create) do |**_|
      self.terminal_id = "fresh-terminal"
      Result.new({"pane_id" => "w1:p2"})
    end
    info.delete("guarded_prompt_origin")
    info.delete("guarded_prompt")
    info.delete("guarded_input_drain")
  end

  def test_terminal_replacement_resumes_same_session_in_fresh_pane_without_touching_old
    replaced_resume_terminal
    result = launch
    assert_equal "w1:p2", result.fetch("pane")
    assert_equal "fresh-terminal", result.fetch("terminal_id")
    assert_equal({"pane" => "w1:p1", "terminal_id" => "term_123"}, result.fetch("previous_terminal"))
    assert_equal Session, result.fetch("agent_session")
    assert_equal "w1:p2", @executor.prompts.last.fetch(:pane)
    assert_empty @executor.closes
    assert_equal 3, @executor.starts.size
  end

  def test_replacement_refuses_live_original_session_or_incomplete_inventory
    replaced_resume_terminal
    [nil, [{"name" => "unclassified", "pane_id" => "w1:p9"}],
      [{"agent" => "unknown", "name" => "unclassified", "pane_id" => "w1:p9"}],
      [{"agent" => "pi", "name" => "different-name", "pane_id" => "w1:p9", "agent_session" => Session}],
      [{"agent" => "pi", "name" => "unknown-session", "pane_id" => "w1:p9"}]].each do |rows|
      @executor.define_singleton_method(:agent_list) { Result.new({"result" => {"agents" => rows}}) }
      assert_raises(Ace::Overseer::Error) { launch }
      assert_equal 2, @executor.starts.size
      assert_empty @executor.closes
    end
  end

  def test_lost_replacement_reply_adopts_exact_session_and_does_not_dispatch_twice
    replaced_resume_terminal
    @executor.define_singleton_method(:agent_start) do |**args|
      super(**args)
      raise Ace::Herdr::ExecutorTimeoutError, "reply lost"
    end
    assert_raises(Ace::Overseer::Error) { launch }
    assert YAML.safe_load_file(@path).dig("execution", "replacement_pending")
    @executor.define_singleton_method(:agent_list) do
      Result.new({"result" => {"agents" => [agent_get("w1:p2").parsed_json.dig("result", "agent")]}})
    end
    assert_equal "running", launch.fetch("state")
    assert_equal 3, @executor.starts.size
    assert_equal 2, @executor.prompts.size
    assert_equal "w1:p2", @executor.prompts.last.fetch(:pane)
  end

  def test_uncertain_resume_prompt_is_not_replayed
    interrupted_worker
    @executor.prompt_failure = true
    assert_raises(Ace::Overseer::Error) { launch }
    assert_equal "resume_prompting", YAML.safe_load_file(@path).dig("execution", "state")
    @executor.prompt_failure = false
    assert_raises(Ace::Overseer::Error) { launch }
    assert_equal 2, @executor.starts.length
    assert_equal 2, @executor.prompts.length
  end

  def test_missing_transcript_does_not_restart_dead_executor
    transcript = interrupted_worker
    File.unlink(transcript)
    assert_raises(Ace::Overseer::Error) { launch }
    assert_equal 1, @executor.starts.length
  end

  def test_native_transport_error_is_not_permission_to_resume
    interrupted_worker
    @executor.define_singleton_method(:agent_get) { |_| raise Ace::Herdr::ExecutorTimeoutError, "unreachable" }
    assert_raises(Ace::Overseer::Error) { launch }
    assert_equal 1, @executor.starts.length
  end

  def test_concurrent_retries_bind_one_real_start_and_one_prompt
    workers = 2.times.map { Thread.new { launch } }
    results = workers.map(&:value)
    assert_equal [false, true], results.map { |r| r.fetch("reused") }.sort_by(&:to_s)
    assert_equal 1, @executor.starts.size
    assert_equal 1, @executor.prompts.size
    saved = YAML.safe_load_file(@path).fetch("execution")
    assert_equal "running", saved.fetch("state")
    assert_equal Session, saved.fetch("agent_session")
    assert_equal "assignment-1", saved.fetch("assignment")
    refute results.any? { |r| r.key?("credentials_directory") }
  end

  def test_native_session_can_be_absent_in_first_pane_receipt
    reads = 0
    @executor.define_singleton_method(:session) { reads += 1; (reads == 1) ? nil : Session.dup }
    assert_equal "running", launch.fetch("state")
    assert_equal 1, @executor.starts.size
    assert_equal 1, @executor.prompts.size
  end

  def test_waits_for_asynchronously_published_session_without_restarting
    @executor.session = nil
    sleeps = 0
    worker = launcher(sleeper: ->(_) { sleeps += 1; @executor.session = Session.dup })
    assert_equal "running", launch(worker).fetch("state")
    assert_equal 1, sleeps
    assert_equal 1, @executor.starts.size
    assert_equal 1, @executor.prompts.size
  end

  def test_identity_timeout_preserves_receipt_and_retry_prompts_existing_worker_once
    @executor.session = nil
    assert_raises(Ace::Overseer::Error) { launch(launcher(identity_timeout: 0)) }
    saved = YAML.safe_load_file(@path).fetch("execution")
    assert_equal "started", saved.fetch("state")
    assert_equal "w1:p1", saved.fetch("pane")
    assert_equal "term_123", saved.fetch("terminal_id")
    assert_empty @executor.prompts
    @executor.session = {"agent" => "pi", "kind" => "path",
      "value" => File.join(@environment.directory, "sessions", "session_12345678-1234-1234-1234-123456789abc.jsonl")}
    assert_equal "running", launch.fetch("state")
    assert launch.fetch("reused")
    assert_equal 1, @executor.starts.size
    assert_equal 1, @executor.prompts.size
  end

  def test_saved_terminal_without_session_cannot_adopt_foreign_pi_session
    @executor.session = nil
    assert_raises(Ace::Overseer::Error) { launch(launcher(identity_timeout: 0)) }
    @executor.session = {"agent" => "pi", "kind" => "path",
      "value" => "/tmp/foreign/sessions/session_12345678-1234-1234-1234-123456789abc.jsonl"}
    assert_raises(Ace::Overseer::Error) { launch }
    assert_empty @executor.prompts
    assert_equal 1, @executor.starts.size
  end

  def test_recovery_refuses_worker_that_has_already_started_work
    @executor.session = nil
    assert_raises(Ace::Overseer::Error) { launch(launcher(identity_timeout: 0)) }
    @executor.session = Session.dup
    @executor.agent_status = "working"
    assert_raises(Ace::Overseer::Error) { launch }
    assert_empty @executor.prompts
    assert_equal 1, @executor.starts.size
  end

  def test_missing_receipt_recovery_requires_matching_private_session_provenance
    @executor.session = nil
    assert_raises(Ace::Overseer::Error) { launch(launcher(identity_timeout: 0)) }
    document = YAML.safe_load_file(@path)
    execution = document.fetch("execution")
    execution.delete("pane")
    execution.delete("terminal_id")
    execution["state"] = "launching"
    File.write(@path, YAML.safe_dump(document))
    @executor.session = Session.dup
    assert_raises(Ace::Overseer::Error) { launch }
    assert_empty @executor.prompts
    @executor.session = {"agent" => "pi", "kind" => "path",
      "value" => File.join(@environment.directory, "sessions", "session_12345678-1234-1234-1234-123456789abc.jsonl")}
    @executor.cwd = "/other-project"
    assert_raises(Ace::Overseer::Error) { launch }
    @executor.cwd = @root
    assert_equal "running", launch.fetch("state")
    assert_equal 1, @executor.starts.size
    assert_equal 1, @executor.prompts.size
  end

  def test_missing_credentials_does_not_leave_a_false_uncertain_launch
    @environment.failure = true
    assert_raises(Ace::Overseer::Error) { launch }
    refute YAML.safe_load_file(@path).key?("execution")
    assert_empty @executor.starts
    @environment.failure = false
    assert_equal "running", launch.fetch("state")
  end

  def test_uncertain_prompt_is_not_submitted_twice
    @executor.prompt_failure = true
    assert_raises(Ace::Overseer::Error) { launch }
    assert_equal "prompting", YAML.safe_load_file(@path).dig("execution", "state")
    assert_raises(Ace::Overseer::Error) { launch }
    assert_equal 1, @executor.starts.size
    assert_equal 1, @executor.prompts.size
    assert File.directory?(@environment.directory), "uncertain live child keeps its credential projection"
  end

  def test_same_terminal_with_replaced_agent_is_neither_reused_nor_closed
    launch
    @executor.session = Session.merge("value" => "87654321-1234-1234-1234-123456789abc")
    assert_raises(Ace::Overseer::Error) { launch }
    assert_raises(Ace::Overseer::Error) { launcher.retire(worktree_path: @root, assignment: "assignment-1") }
    assert_empty @executor.closes
    assert File.directory?(@environment.directory)
  end

  def test_incompatible_lease_runtime_preserves_native_executor_before_retirement
    launch
    document = YAML.safe_load_file(@path)
    document.fetch("execution")["lease"] = "lease-test"
    File.write(@path, YAML.safe_dump(document))
    incompatible = -> { raise Ace::Overseer::Error, "incompatible lease runtime" }
    Ace::Overseer::Molecules::WorkerLease.stub(:current, incompatible) do
      assert_raises(Ace::Overseer::Error) { launcher.retire(worktree_path: @root, assignment: "assignment-1") }
    end
    assert_empty @executor.closes
    assert_equal document, YAML.safe_load_file(@path)
  end

  def test_retirement_closes_exact_executor_and_cleans_private_projection_once
    launch
    launcher.retire(worktree_path: @root, assignment: "assignment-1")
    launcher.retire(worktree_path: @root, assignment: "assignment-1")
    assert_equal ["w1:p1"], @executor.closes
    refute File.exist?(File.join(@environment.directory, "auth.json"))
    assert File.directory?(@environment.directory), "session evidence directory is retained"
    assert_equal "retired", YAML.safe_load_file(@path).dig("execution", "state")
    refute YAML.safe_load_file(@path).fetch("execution").key?("credentials_directory")
    assert_raises(Ace::Overseer::Error) { launch }
    assert_equal 1, @executor.starts.size
  end

  def test_restored_panel_without_live_agent_is_not_reused
    launch
    @executor.interactive_ready = false
    assert_raises(Ace::Overseer::Error) { launch }
    assert_equal 1, @executor.starts.size
  end

  def test_real_child_receives_worktree_and_environment_and_is_retired_once
    @executor = ProcessExecutor.new
    @executor.cwd = @root
    @environment.variables = {"ACE_TOOLCHAIN" => "installed", "ACE_TEST_ROLE_VALUE" => "scoped-fixture",
      "ACE_TEST_ASSIGNMENT" => "assignment-1"}
    previous = ENV["ACE_TEST_AMBIENT_SECRET"]
    ENV["ACE_TEST_AMBIENT_SECRET"] = "ambient-must-not-cross"
    first = launch
    repeated = launch
    assert_equal false, first.fetch("reused")
    assert_equal true, repeated.fetch("reused")
    assert_equal 1, @executor.starts.size
    record = @executor.record
    assert_equal File.realpath(@root), record.fetch("cwd")
    assert_equal "installed", record.fetch("toolchain")
    assert_equal "scoped-fixture", record.fetch("role_value")
    assert_nil record.fetch("ambient")
    identity = Ace::Herdr::Atoms::NativeAgentSession.normalize(
      {"agent" => "pi", "kind" => "path", "value" => record.fetch("session")}, agent: "pi")
    assert_equal identity, first.fetch("agent_session")
    report_path = File.join(@environment.directory, "report.json")
    Timeout.timeout(5) { sleep 0.01 until File.file?(report_path) }
    assert_equal "assignment-1", JSON.parse(File.read(report_path)).fetch("assignment")
    launcher.retire(worktree_path: @root, assignment: "assignment-1")
    assert_raises(Errno::ESRCH) { Process.kill(0, record.fetch("pid")) }
    refute File.exist?(File.join(@environment.directory, "auth.json"))
    assert File.file?(record.fetch("session")), "real child session evidence survives cleanup"
  ensure
    previous ? ENV["ACE_TEST_AMBIENT_SECRET"] = previous : ENV.delete("ACE_TEST_AMBIENT_SECRET")
    @executor.stop if @executor.respond_to?(:stop)
  end

  def test_unbound_running_assignment_is_never_started_again
    @state.state = "running"
    assert_raises(Ace::Overseer::Error) { launch }
    assert_empty @executor.starts
  end

  def test_failed_assignment_with_linked_retry_recovers_same_assignment_with_seeded_environment
    # Regression (8yf.t.3ew, retry-refusal): the managed recovery starts
    # ONE replacement executor on the SAME assignment through the fully
    # seeded session environment (credentials projection + scoped env),
    # and records the recovery receipt.
    @state.state = "failed"
    @state.recovery = true
    result = launch(recovery: true)
    assert_equal "running", result.fetch("state")
    assert_equal "assignment-1", result.fetch("assignment")
    assert_equal false, result.fetch("reused")
    assert_equal 1, @executor.starts.size
    assert_equal 1, @executor.prompts.size
    saved = YAML.safe_load_file(@path).fetch("execution")
    assert_equal true, saved.fetch("recovery")
    assert File.directory?(saved.fetch("credentials_directory")),
      "recovery launch projects the seeded session environment"
    assert File.file?(File.join(saved.fetch("credentials_directory"), "auth.json"))
    @executor.envs.each do |environment|
      assert_equal saved.fetch("credentials_directory"), environment.fetch("PI_CODING_AGENT_DIR")
    end
  end

  def test_recovery_flag_alone_never_starts_an_ineligible_assignment
    @state.state = "failed"
    @state.recovery = false
    assert_raises(Ace::Overseer::Error) { launch(recovery: true) }
    assert_empty @executor.starts

    @state.state = "running"
    @state.recovery = true
    assert_raises(Ace::Overseer::Error) { launch(recovery: true) }
    assert_empty @executor.starts

    # Review fix (8yf.t.3ew): a recovered (completed) aggregate is a
    # finished leg — the recovery flag alone must never re-launch it.
    @state.state = "completed"
    @state.recovery = false
    assert_raises(Ace::Overseer::Error) { launch(recovery: true) }
    assert_empty @executor.starts
  end

  def test_recovery_without_flag_refuses_failed_assignment
    @state.state = "failed"
    @state.recovery = true
    assert_raises(Ace::Overseer::Error) { launch }
    assert_empty @executor.starts
  end

  def test_recovery_with_still_running_receipt_refuses_instead_of_silent_reuse
    # Review fix (8yf.t.3ew, 8yf7y9l9): a recovery launch must replace an
    # ENDED executor. A still-running receipt with a live idle agent is
    # silently reused by the ordinary path (no prompt, no retry dispatch
    # — a no-op recovery loop), so managed recovery refuses it: the
    # manager reconciles the live executor via process-reports/retire
    # first. No second executor starts either way.
    launch
    @state.state = "failed"
    @state.recovery = true
    saved = YAML.safe_load_file(@path).fetch("execution")
    assert_equal "running", saved.fetch("state")
    starts_before = @executor.starts.size

    error = assert_raises(Ace::Overseer::Error) { launch(recovery: true) }

    assert_includes error.message, "recorded executor is still running; retire it via process-reports before managed recovery"
    assert_equal starts_before, @executor.starts.size, "no duplicate executor"
    assert_equal 1, @executor.prompts.size, "no repeated prompt on the live agent"
  end

  def test_recovery_with_running_receipt_and_dead_agent_refuses_too
    # The dead-agent variant: the receipt claims running but the agent
    # is gone — still not a recovery launch (resume/recovery semantics
    # stay separated); the manager retires it first.
    launch
    @state.state = "failed"
    @state.recovery = true
    @executor.dead = true
    starts_before = @executor.starts.size

    error = assert_raises(Ace::Overseer::Error) { launch(recovery: true) }

    assert_includes error.message, "recorded executor is still running"
    assert_equal starts_before, @executor.starts.size
  ensure
    @executor.dead = false
  end

  def test_recovery_never_bypasses_an_uncertain_start
    # Review fix (8yf.t.3ew, 8yf7y9lc): a recovery launch while the
    # commission receipt is launching/started keeps the uncertain-start
    # refusal — a recorded uncertain start is a blocker, never permission
    # to duplicate it.
    File.write(@path, YAML.safe_dump(@config.to_h.merge(
      "execution" => {"agent" => "coworker-assignment-1", "state" => "launching"})))
    @state.state = "failed"
    @state.recovery = true
    error = assert_raises(Ace::Overseer::Error) { launch(recovery: true) }
    assert_includes error.message, "unconfirmed executor already has assignment activity"
    assert_empty @executor.starts
  end

  def test_retired_executor_with_linked_retry_starts_replacement_on_same_assignment
    launch
    launcher.retire(worktree_path: @root, assignment: "assignment-1")
    assert_equal ["w1:p1"], @executor.closes
    @state.state = "failed"
    @state.recovery = true
    # The replacement arrives in a fresh pane; the old pane stays closed.
    @executor.terminal_id = "replacement-terminal"
    @executor.session = Session.merge("value" => "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee")
    @executor.define_singleton_method(:pane_get) do |pane|
      Result.new({"result" => {"pane" => {"pane_id" => pane, "terminal_id" => terminal_id,
        "agent" => "pi", "agent_session" => session, "cwd" => cwd}}})
    end

    result = launch(recovery: true)

    assert_equal "running", result.fetch("state")
    assert_equal "assignment-1", result.fetch("assignment")
    assert_equal 2, @executor.starts.size
    assert_equal 2, @executor.prompts.size
    saved = YAML.safe_load_file(@path).fetch("execution")
    assert_equal true, saved.fetch("recovery")
    assert File.directory?(saved.fetch("credentials_directory")),
      "live replacement keeps its seeded session projection for later cleanup"
    refute result.key?("credentials_directory"), "returned receipt never leaks credential paths"
    assert_equal ["w1:p1"], @executor.closes, "retirement happened exactly once"
  end

  def test_predecessor_needs_retirement_even_when_its_assignment_completed
    File.write(File.join(File.dirname(@path), "previous.yml"), YAML.safe_dump({"execution" => {"state" => "running"}}))
    assert_raises(Ace::Overseer::Error) { launch }
    assert_empty @executor.starts
  end

  def test_readiness_and_recipient_use_native_coordinator_root_not_target_cwd
    @executor.cwd = @root
    FileUtils.mkdir_p(File.join(@root, ".ace/overseer"))
    FileUtils.mkdir_p(File.join(@root, ".ace-local/overseer"))
    File.write(File.join(@root, ".ace-local/overseer/eyes.json"), JSON.generate("recipient" => "lab-overseer"))
    observed = []
    eyes = Object.new
    eyes.define_singleton_method(:ready?) { |**values| observed << values; true }
    resolver = Object.new
    resolver.define_singleton_method(:resolve) { |cwd:| cwd }
    worker = Ace::Overseer::Molecules::CoworkerLauncher.new(executor: @executor,
      env: {"HERDR_PANE" => "w1:p9"}, eyes: eyes, root_resolver: resolver)
    assert worker.ready!
    assert_equal @root, observed.first.fetch(:root)
    assert_includes observed.first.fetch(:required_sources), "project_sessions"
    assert_equal "lab-overseer", worker.recipient
    File.write(File.join(@root, ".ace/overseer/config.yml"), YAML.safe_dump("start" => {"scope" => "project"}))
    worker.ready!
    refute_includes observed.last.fetch(:required_sources), "project_sessions"
  end

  def test_resume_dead_accepts_done_agent_status_from_previous_turn_on_pane
    interrupted_worker
    @executor.agent_status = "done"
    result = launch
    assert_equal "running", result.fetch("state")
    assert result.fetch("resumed")
    assert_equal 2, @executor.starts.length
    assert_equal 2, @executor.prompts.length
  end

  # --- Project model policy (Captain 8zhsjs/8zilvs; 8zi.t.m4v) -----------------
  #
  # Every executor start or prompt first applies the target worktree's own
  # versioned policy (the real loader reads .ace/llm/config.yml through the
  # cascade). The refusal precedes any credential, environment, agent start
  # or prompt; a branch that predates the policy is not grandfathered.

  def test_launch_refuses_a_worktree_without_a_policy_before_any_start_or_prompt
    with_worktree_policy do
      remove_worktree_policy

      error = assert_raises(Ace::Overseer::Error) { launch(real_policy_launcher) }

      assert_match(/\Aexecutor launch refused: model policy .*: no model policy is declared for #{@root}/, error.message)
      assert_empty @executor.starts, "no agent start"
      assert_empty @executor.prompts, "no prompt"
      assert_nil @environment.directory, "no credential directory"
      assert_nil YAML.safe_load_file(@path)["execution"], "no execution receipt is recorded"
    end
  end

  def test_launch_refuses_a_worktree_whose_roles_keep_another_model
    stale = Marshal.load(Marshal.dump(COMPLIANT_LLM))
    stale["llm"]["roles"]["review-default"] = ["pi:zai/glm-5.3:high@ro"]
    with_worktree_policy(stale) do
      error = assert_raises(Ace::Overseer::Error) { launch(real_policy_launcher) }

      assert_match(/\Aexecutor launch refused: model policy .*: role 'review-default' selects "pi:zai\/glm-5\.3:high@ro"; every role resolves to pi:zai\/glm-5\.4 only/, error.message)
      assert_empty @executor.starts
      assert_empty @executor.prompts
      assert_nil @environment.directory
    end
  end

  def test_launch_refuses_a_worktree_with_fallback_enabled
    stale = Marshal.load(Marshal.dump(COMPLIANT_LLM))
    stale["llm"]["fallback"] = {"enabled" => true}
    with_worktree_policy(stale) do
      error = assert_raises(Ace::Overseer::Error) { launch(real_policy_launcher) }

      assert_includes error.message, "llm.fallback.enabled must be false (no fallback of any kind)"
      assert_empty @executor.starts
      assert_nil @environment.directory
    end
  end

  def test_launch_refuses_a_worktree_whose_policy_allows_another_active_provider
    stale = Marshal.load(Marshal.dump(COMPLIANT_LLM))
    stale["llm"]["providers"]["active"] = %w[pi codex]
    with_worktree_policy(stale) do
      error = assert_raises(Ace::Overseer::Error) { launch(real_policy_launcher) }

      assert_includes error.message, "llm.providers.active must be [pi] (got [\"pi\", \"codex\"])", error.message
      assert_empty @executor.starts
    end
  end

  def test_launch_refuses_a_worktree_whose_policy_allows_external_planning
    stale = Marshal.load(Marshal.dump(COMPLIANT_LLM))
    stale["llm"]["policy"]["planning"] = "external"
    with_worktree_policy(stale) do
      error = assert_raises(Ace::Overseer::Error) { launch(real_policy_launcher) }
      assert_empty @executor.starts
      assert_nil @environment.directory
      assert_includes error.message, "llm.policy.planning must be inline (got \"external\"): executor roles plan in their own session; no external planner, no planner subprocess"
    end
  end

  def test_launch_refuses_when_the_resolved_launch_model_is_not_the_policy_model
    with_worktree_policy do
      @environment.launch_model = {provider: "zai", model: "glm-5.3"}

      error = assert_raises(Ace::Overseer::Error) { launch(real_policy_launcher) }

      assert_includes error.message, "the resolved launch model is pi zai/glm-5.3; every session must start on pi:zai/glm-5.4"
      assert_empty @executor.starts
      assert_empty @executor.prompts
      assert_nil @environment.directory, "the model is verified before a credential directory exists"
    end
  end

  def test_installed_policy_checks_precede_worker_lease_issuance
    claims = []
    worker = Object.new
    worker.define_singleton_method(:activate!) do |owner, config, root|
      claims << [owner, config.assignment, root]
      "lease-1"
    end
    owner = Object.new
    Ace::Overseer::Molecules::ManagerOperations.stub(:guard!, owner) do
      Ace::Overseer::Molecules::WorkerLease.stub(:current, worker) do
        runner = real_policy_launcher(env: {"ACE_TOOLCHAIN" => "installed"})
        with_worktree_policy do
          @environment.launch_model = {provider: "zai", model: "glm-5.3"}
          error = assert_raises(Ace::Overseer::Error) { launch(runner) }
          assert_includes error.message, "the resolved launch model"
          assert_empty claims
          assert_nil @environment.directory
          assert_empty @executor.starts

          @environment.launch_model = {provider: "zai", model: "glm-5.4"}
          remove_worktree_policy
          error = assert_raises(Ace::Overseer::Error) { launch(runner) }
          assert_includes error.message, "no model policy"
          assert_empty claims

          write_worktree_policy
          # This project executor double deliberately has no private SDK
          # reservation. A valid model can obtain the lease and start, but
          # it must still pass the installed isolation check before input.
          error = assert_raises(Ace::Overseer::Error) { launch(runner) }
          assert_equal "installed executor session is outside its private directory", error.message
          assert_equal [[owner, "assignment-1", @root]], claims
          assert_equal "lease-1", YAML.safe_load_file(@path).dig("execution", "lease")
          assert_equal ["--model", "zai/glm-5.4"], @executor.starts.fetch(0).fetch(:args).take(2)
          assert_empty @executor.prompts
        end
      end
    end
  end

  def test_compliant_worktree_launches_the_policy_model_explicitly
    with_worktree_policy do
      result = launch(real_policy_launcher)

      assert_equal "running", result.fetch("state")
      assert_equal [{provider: "zai", model: "glm-5.4"}, "worker"], @environment.verified
      args = @executor.starts.last.fetch(:args)
      assert_equal ["--model", "zai/glm-5.4", "--append-system-prompt", "/packaged/worker.md"], args
      assert_equal 1, @executor.prompts.length
    end
  end

  def test_every_role_verifies_the_policy_model_including_nested_and_bootstrap_roles
    %w[worker reviewer integrator bootstrap-worker bootstrap-verifier].each do |role|
      with_worktree_policy do
        @config = Ace::Coworker::Models::Config.new(role: role, task: "8xg.t.abc", assignment: "assignment-1",
          instructions: "wfi://coworker/#{role}", start_prompt: "Work on the task", overseer: "overseer", source_path: @path)
        @brief = Ace::Coworker::Models::Brief.new(config: @config, instructions_source: "/packaged/#{role}.md",
          task_path: "/task.s.md", assignment_snapshot: @state, project_root: @root)
        File.write(@path, YAML.safe_dump(@config.to_h))
        @executor.starts.clear
        @executor.prompts.clear
        @environment.launch_model = {provider: "zai", model: "glm-5.3"}

        error = assert_raises(Ace::Overseer::Error, role) { launch(real_policy_launcher) }

        assert_includes error.message, "every session must start on pi:zai/glm-5.4", role
        assert_empty @executor.starts, role
      end
    end
  end

  def test_dead_executor_resume_refuses_a_worktree_that_no_longer_carries_the_policy
    with_worktree_policy do
      interrupted_worker
      original_directory = @retained_directory
      remove_worktree_policy

      error = assert_raises(Ace::Overseer::Error) { launch(real_policy_launcher) }

      assert_match(/\Aexecutor launch refused: model policy .*: no model policy is declared for #{@root}/, error.message)
      assert_equal 1, @executor.starts.length, "no replacement start"
      assert_equal 1, @executor.prompts.length, "no resume prompt"
      assert File.file?(File.join(original_directory, "auth.json")), "the prior credentials are not cleaned for a refused resume"
    end
  end

  def test_a_live_executor_receipt_is_not_reused_in_a_worktree_that_no_longer_carries_the_policy
    with_worktree_policy do
      launch(real_policy_launcher)
      remove_worktree_policy
      @state.state = "running"

      error = assert_raises(Ace::Overseer::Error) { launch(real_policy_launcher) }

      assert_match(/\Aexecutor launch refused: model policy .*: no model policy is declared for #{@root}/, error.message)
      assert_equal 1, @executor.starts.length
      assert_equal 1, @executor.prompts.length, "no input reaches the live executor"
    end
  end

  def test_managed_recovery_refuses_a_worktree_that_no_longer_carries_the_policy
    with_worktree_policy do
      launch(real_policy_launcher)
      real_policy_launcher.retire(worktree_path: @root, assignment: "assignment-1")
      remove_worktree_policy
      @state.state = "failed"
      @state.recovery = true

      error = assert_raises(Ace::Overseer::Error) { launch(real_policy_launcher, recovery: true) }

      assert_match(/\Aexecutor launch refused: model policy .*: no model policy is declared for #{@root}/, error.message)
      assert_equal 1, @executor.starts.length, "no replacement executor"
    end
  end

  def test_policy_violations_surface_as_overseer_errors_naming_the_policy
    with_worktree_policy do
      stale = Marshal.load(Marshal.dump(COMPLIANT_LLM))
      stale["llm"]["roles"]["assign-executor"] = ["pi:zai/glm-5.4:medium@yolo", "codex:gpt@yolo"]
      write_worktree_policy(stale)

      error = assert_raises(Ace::Overseer::Error) { launch(real_policy_launcher) }

      assert_match(/\Aexecutor launch refused: model policy #{@root}\/\.ace\/llm\/config\.yml -> .* \(llm\.policy\): role 'assign-executor' must list exactly one candidate \(got 2\)/, error.message)
    end
  end
end
