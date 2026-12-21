# frozen_string_literal: true

require_relative "../../test_helper"
require_relative "../../support/auto_toolchain"

module Organisms
  # Task 8xs.t.pu0.1: start/reuse/blocked semantics of the project
  # overseer session, herdr-backed, with a fake executor and a real
  # temporary git repository for root resolution.
  #
  # The fake executor models the project shell (runtime setup, pane run,
  # agent start); the installed-agent branch has its own tests below with an
  # explicit env:, so every test here selects the project-bundle branch.
  class StartOrchestratorTest < Minitest::Test
    include AutoToolchain

    GUIDE = "wfi://overseer/start"

    class FakePaneResult
      def initialize(payload)
        @payload = payload
      end

      def parsed_json
        @payload
      end
    end

    # Minimal HerdrExecutor fake answering by command shape.
    class FakeExecutor
      attr_reader :agent_started, :prompts, :tabs

      def initialize(panes: [], pane_current: {}, pane_of_tab: "p1", alive: true,
        state: "idle")
        @panes = panes
        @pane_current = pane_current
        @pane_of_tab = pane_of_tab
        @alive = alive
        @state = state
        @agent_started = []
        @prompts = []
        @tabs = []
      end

      def pane_list(workspace_id: nil)
        rows = @panes.map do |pane|
          pane.transform_keys { |key| {"id" => "pane_id", "title" => "terminal_title"}.fetch(key, key) }
            .merge("tab_id" => pane["tab_id"] || "t-#{pane['id']}")
        end
        FakePaneResult.new({"result" => {"panes" => rows}})
      end

      def tab_list(workspace_id: nil)
        rows = @panes.map do |pane|
          {"tab_id" => pane["tab_id"] || "t-#{pane['id']}",
           "label" => pane["tab_label"] || pane["title"], "workspace_id" => pane["workspace_id"]}
        end.uniq
        FakePaneResult.new({"result" => {"tabs" => rows}})
      end

      def pane_current
        FakePaneResult.new(@pane_current)
      end

      # Realistic agent_get payload: the agent lives under result.agent
      # with its herdr session state; no agent -> AgentNotFoundError.
      def agent_get(_pane)
        raise Ace::Herdr::AgentNotFoundError, "no agent" unless @alive

        FakePaneResult.new({"result" => {"agent" => {"agent_status" => @state}}})
      end

      def tab_create(workspace_id:, label:, cwd: nil, focus: nil)
        @tabs << {workspace_id: workspace_id, label: label, cwd: cwd}
        FakePaneResult.new({"result" => {"root_pane" => {"pane_id" => @pane_of_tab}}})
      end

      def pane_run(_pane, _command)
        FakePaneResult.new({"result" => {}})
      end

      def pane_wait_output(_pane, pattern:, timeout_ms:)
        FakePaneResult.new({"result" => {}})
      end

      def agent_start(name:, kind:, pane:, timeout_ms:, args: [], env_file: nil)
        @agent_started << {name: name, kind: kind, pane: pane, timeout_ms: timeout_ms, args: args, environment: env_file && JSON.parse(File.read(env_file))}
        FakePaneResult.new({"status" => "ready"})
      end

      def agent_prompt(pane:, text:, wait: false, timeout_ms: nil, until_states: nil)
        @prompts << {pane: pane, text: text, wait: wait, timeout_ms: timeout_ms, until_states: until_states}
        activity = @state == "blocked" ? "blocked" : "working"
        FakePaneResult.new({"result" => {"type" => "agent_prompted", "agent" => {"agent_status" => activity}}})
      end
    end

    def setup
      @dir = Dir.mktmpdir
      @root = File.join(@dir, "project")
      FileUtils.mkdir_p(@root)
      @root = File.realpath(@root)
      `git -C #{@root.shellescape} init --quiet`
      File.write(File.join(@root, "guide.md"), "# guide\n")
      @config = {"start" => {"scope" => "project", "profile" => "ovs",
                             "instructions" => "wfi://overseer/start"},
                 "profiles" => {"ovs" => {"harness" => "pi", "model" => "zai/glm-5.3-flash",
                                          "thinking" => "high"}}}
      @nav_runner = ->(argv, _cwd) {
        {"status" => "ok", "out" => "#{File.join(@root, "guide.md")}\n", "err" => ""}
      }
    end

    def teardown
      FileUtils.remove_entry(@dir) if @dir
    end

    def orchestrator(executor, cwd: @root, config: @config, workspace: nil, evidence: false)
      eyes = Object.new
      eyes.define_singleton_method(:ready?) { |**| evidence }
      Ace::Overseer::Organisms::StartOrchestrator.new(
        config: config, executor: executor, nav_runner: @nav_runner, workspace: workspace, cwd: cwd, eyes_evidence: eyes
      )
    end

    def test_first_start_creates_one_session_with_profile_and_guide
      executor = FakeExecutor.new(pane_current: {"result" => {"workspace_id" => "ws1"}})

      report = orchestrator(executor).call

      assert_equal "started", report["status"]
      assert_equal @root, report["root"]
      assert_equal "overseer-project", report["label"]
      assert_equal "ws1", report["workspace"]
      assert_equal "p1", report["pane"]
      assert_equal({"source" => GUIDE, "path" => File.join(@root, "guide.md")},
        report["instructions"])
      assert_equal 1, executor.tabs.size
      assert_equal @root, executor.tabs.first[:cwd]
      start = executor.agent_started.first
      assert_equal "ace-overseer-#{Digest::SHA256.hexdigest(@root)[0, 12]}", start[:name]
      assert_equal "pi", start[:kind]
      assert_equal File.join(@root, ".ace-local/overseer/eyes.json"), start[:environment]["ACE_OVERSEER_EYES_CONFIG"]
      assert_equal ["--model", "zai/glm-5.3-flash", "--thinking", "high",
        "--append-system-prompt", File.join(@root, "guide.md")], start[:args]
    end

    def test_installed_manager_restart_requires_a_confirmed_exit
      row = {"pane_id" => "p1", "name" => "ace-overseer-aaaaaaaaaaaa-111111", "terminal_id" => "t1",
        "interactive_ready" => true, "agent_status" => "idle"}
      info = {"pane_id" => "p1", "shell_pid" => 21, "foreground_process_group_id" => 21,
        "foreground_processes" => [{"pid" => 21}], "guarded_prompt" => true, "guarded_input_drain" => true,
        "guarded_prompt_origin" => {"terminal_id" => "t1"}}
      executor = FakeExecutor.new
      executor.define_singleton_method(:agent_get) { |_| FakePaneResult.new("result" => {"agent" => row}) }
      executor.define_singleton_method(:pane_process_info) { |_| FakePaneResult.new("result" => {"process_info" => info}) }
      subject = Ace::Overseer::Organisms::StartOrchestrator.new(config: @config, executor: executor,
        nav_runner: @nav_runner, cwd: @root, env: {"ACE_TOOLCHAIN" => "installed"})
      assert_nil subject.send(:agent_state, "p1")
      row["launch_pending"] = true
      assert_raises(Ace::Overseer::Error) { subject.send(:agent_state, "p1") }
      row.delete("launch_pending")
      info["guarded_input_drain"] = false
      assert_raises(Ace::Overseer::Error) { subject.send(:agent_state, "p1") }
      assert_empty executor.prompts
    end

    def test_failed_installed_agent_start_closes_pane_before_removing_credentials
      credentials = Dir.mktmpdir("ace-session-")
      File.write(File.join(credentials, "auth.json"), "{}")
      environment = Object.new
      environment.define_singleton_method(:with_environment) do |**_, &block|
        block.call("/private/environment.json", credentials, [])
      end
      executor = FakeExecutor.new(pane_current: {"result" => {"workspace_id" => "ws1"}})
      executor.define_singleton_method(:agent_start) { |**_| raise Ace::Herdr::WaitTimeoutError, "start timed out" }
      closed = []
      executor.define_singleton_method(:pane_close) do |pane|
        raise "credentials deleted before process closure" unless File.file?(File.join(credentials, "auth.json"))
        closed << pane
      end
      subject = Ace::Overseer::Organisms::StartOrchestrator.new(config: @config, executor: executor,
        nav_runner: @nav_runner, cwd: @root, env: {"ACE_TOOLCHAIN" => "installed"})
      Ace::Overseer::Molecules::SessionEnvironment.stub(:new, environment) do
        report = subject.call
        assert_equal "blocked", report["status"]
      end
      assert_equal ["p1"], closed
      refute File.exist?(File.join(credentials, "auth.json"))
    ensure
      FileUtils.remove_entry(credentials) if credentials && File.exist?(credentials)
    end

    def test_failed_installed_agent_preserves_credentials_when_closure_is_uncertain
      credentials = Dir.mktmpdir("ace-session-")
      environment = Object.new
      environment.define_singleton_method(:with_environment) { |**_, &block| block.call("/private/environment.json", credentials, []) }
      executor = FakeExecutor.new(pane_current: {"result" => {"workspace_id" => "ws1"}})
      executor.define_singleton_method(:agent_start) { |**_| raise Ace::Herdr::WaitTimeoutError, "start timed out" }
      executor.define_singleton_method(:pane_close) { |_| raise Ace::Herdr::ExecutorError, "owner unavailable" }
      subject = Ace::Overseer::Organisms::StartOrchestrator.new(config: @config, executor: executor,
        nav_runner: @nav_runner, cwd: @root, env: {"ACE_TOOLCHAIN" => "installed"})
      Ace::Overseer::Molecules::SessionEnvironment.stub(:new, environment) do
        report = subject.call
        assert_equal "blocked", report["status"]
        assert_match(/cleanup is unconfirmed/, report["message"])
      end
      assert File.directory?(credentials)
    ensure
      FileUtils.remove_entry(credentials) if credentials && File.exist?(credentials)
    end

    def test_foreground_start_reports_missing_working_directory
      report = orchestrator(FakeExecutor.new, cwd: File.join(@root, "missing")).bootstrap(dry_run: true)
      assert_equal "blocked", report["status"]
      assert_match(/working directory/, report["message"])
    end

    def test_foreground_start_uses_managed_pi_extensions
      flags = ["--no-extensions", "--extension", "/opt/ace/wake/index.js"]
      Ace::Herdr::Molecules::InstalledPiExtensions.stub(:arguments, flags) do
        report = orchestrator(FakeExecutor.new).bootstrap(dry_run: true)
        assert_equal "dry_run", report["status"]
        assert_includes report["command"], "/opt/ace/wake/index.js"
        assert_includes report["command"], "--no-extensions"
      end
    end

    def test_foreground_start_blocks_if_managed_extensions_are_unsafe
      failure = -> { raise Ace::Herdr::ExecutorUnavailableError, "unsafe extensions" }
      Ace::Herdr::Molecules::InstalledPiExtensions.stub(:arguments, failure) do
        report = orchestrator(FakeExecutor.new).bootstrap(dry_run: true)
        assert_equal "blocked", report["status"]
        assert_match(/unsafe extensions/, report["message"])
      end
    end

    def test_first_start_sends_the_first_prompt_after_the_agent_is_started
      executor = FakeExecutor.new(pane_current: {"result" => {"workspace_id" => "ws1"}})

      report = orchestrator(executor).call

      assert_equal "started", report["status"]
      assert_equal 1, executor.agent_started.size
      prompt = executor.prompts.find { |entry| entry[:pane] == report["pane"] }
      assert prompt, "a prompt must reach the started agent"
      assert_equal Ace::Overseer::Atoms::StartContract::FIRST_TURN_PROMPT,
        prompt[:text]
      # the prompt FOLLOWS agent_start: the session's first turn only
      # begins once the interactive agent is ready for input
      assert executor.agent_started.all? { |started| started[:pane] == prompt[:pane] }
    end

    def test_unconfirmed_runtime_setup_blocks_harness_and_cleans_handoff
      executor = FakeExecutor.new(pane_current: {"result" => {"workspace_id" => "ws1"}})
      executor.define_singleton_method(:pane_wait_output) do |_pane, **_args|
        raise Ace::Herdr::WaitTimeoutError, "no environment acknowledgement"
      end

      report = orchestrator(executor).call

      assert_equal "blocked", report["status"]
      assert_match(/runtime setup was not confirmed/, report["message"])
      assert_empty executor.agent_started
      assert_empty executor.prompts
      assert_empty Dir.glob(File.join(@root, ".ace-local/overseer/runtime-start/*.sh"))
    end

    def test_idle_reused_session_is_unconfirmed_without_repeating_prompt
      panes = [{"id" => "p7", "title" => "overseer-project", "cwd" => @root}]
      executor = FakeExecutor.new(panes: panes,
        pane_current: {"result" => {"workspace_id" => "ws1"}})

      report = orchestrator(executor).call

      assert_equal "reused", report["status"]
      assert_equal true, report["prompt_failed"]
      assert_empty executor.prompts
    end

    def test_owner_reuse_uses_tab_label_after_pi_changes_terminal_title
      panes = [{"id" => "p7", "tab_id" => "t7", "tab_label" => "overseer-project",
                "title" => "π - project", "cwd" => @root}]
      executor = FakeExecutor.new(panes: panes, state: "working")
      report = orchestrator(executor).call
      assert_equal "reused", report["status"], report.inspect
      assert_equal "p7", report["pane"]
      assert_empty executor.tabs
      assert_empty executor.agent_started
    end

    def test_duplicate_live_owner_tabs_are_blocked_without_starting_another_agent
      panes = %w[p7 p8].map do |id|
        {"id" => id, "tab_label" => "overseer-project", "title" => "π - project", "cwd" => @root}
      end
      executor = FakeExecutor.new(panes: panes, state: "working")
      report = orchestrator(executor).call
      assert_equal "blocked", report["status"]
      assert_match(/ambiguous session/, report["message"])
      assert_empty executor.tabs
      assert_empty executor.agent_started
    end

    def test_replaced_dead_tab_does_not_hide_the_unique_live_owner
      panes = %w[p7 p8].map do |id|
        {"id" => id, "tab_label" => "overseer-project", "title" => "π - project", "cwd" => @root}
      end
      executor = FakeExecutor.new(panes: panes, state: "working")
      def executor.agent_get(pane)
        raise Ace::Herdr::AgentNotFoundError, "old owner exited" if pane == "p7"
        super
      end
      report = orchestrator(executor).call
      assert_equal "reused", report["status"], report.inspect
      assert_equal "p8", report["pane"]
      assert_empty executor.tabs
    end

    def test_multiple_retained_dead_tabs_allow_one_fresh_session
      panes = %w[p7 p8].map do |id|
        {"id" => id, "tab_label" => "overseer-project", "title" => "shell", "cwd" => @root}
      end
      executor = FakeExecutor.new(panes: panes, alive: false,
        pane_current: {"result" => {"workspace_id" => "ws1"}})

      report = orchestrator(executor).call

      assert_equal "started", report["status"], report.inspect
      assert_equal "p1", report["pane"]
      assert_nil report["replaced_pane"], "no retained panel is taken over"
      assert_equal 1, executor.tabs.length
      assert_equal 1, executor.agent_started.length
    end

    def test_split_owner_tab_is_ambiguous_and_never_taken_over
      panes = %w[p7 p8].map do |id|
        {"id" => id, "tab_id" => "t7", "tab_label" => "overseer-project", "title" => "shell", "cwd" => @root}
      end
      executor = FakeExecutor.new(panes: panes)
      report = orchestrator(executor).call
      assert_equal "blocked", report["status"]
      assert_match(/no unique owner pane/, report["message"])
      assert_empty executor.tabs
    end

    def test_explicit_workspace_seam_replaces_ambient_resolution
      # no ambient herdr context: pane_current reports no workspace
      executor = FakeExecutor.new(pane_current: {"result" => {}})

      report = orchestrator(executor, workspace: "ws-lab").call

      assert_equal "started", report["status"], report.inspect
      assert_equal "ws-lab", report["workspace"]
      assert_equal "ws-lab", executor.tabs.first[:workspace_id]
    end

    def test_second_start_does_not_repeat_an_unconfirmed_idle_owner_prompt
      panes = [{"id" => "p7", "title" => "overseer-project", "cwd" => @root}]
      executor = FakeExecutor.new(panes: panes,
        pane_current: {"result" => {"workspace_id" => "ws1"}})

      report = orchestrator(executor).call

      assert_equal "reused", report["status"]
      assert_equal "p7", report["pane"]
      assert_equal true, report["prompt_failed"]
      assert_match(/not yet verified/, report["message"])
      assert_empty executor.tabs, "reuse must not create a second session"
      assert_empty executor.agent_started
      assert_empty executor.prompts, "idle cannot prove a prior prompt was not delivered"
    end

    def test_a_working_reused_agent_is_never_interrupted
      panes = [{"id" => "p7", "title" => "overseer-project", "cwd" => @root}]
      executor = FakeExecutor.new(panes: panes, state: "working",
        pane_current: {"result" => {"workspace_id" => "ws1"}})

      report = orchestrator(executor).call

      assert_equal "reused", report["status"]
      assert_equal true, report["prompt_failed"],
        "working alone does not identify the original prompt or confirm observation"
      assert_match(/not yet verified/, report["message"])
      assert_empty executor.prompts, "a working agent is never prompted"
    end

    def test_a_blocked_reused_agent_is_not_ready_or_prompted_again
      panes = [{"id" => "p7", "title" => "overseer-project", "cwd" => @root}]
      executor = FakeExecutor.new(panes: panes, state: "blocked",
        pane_current: {"result" => {"workspace_id" => "ws1"}})
      report = orchestrator(executor).call
      assert_equal "reused", report["status"]
      assert_equal true, report["prompt_failed"]
      assert_match(/blocked/, report["message"])
      assert_empty executor.prompts
    end

    def test_initial_prompt_that_leaves_an_agent_blocked_is_not_ready
      executor = FakeExecutor.new(state: "blocked", pane_current: {"result" => {"workspace_id" => "ws1"}})
      report = orchestrator(executor).call
      assert_equal "started", report["status"]
      assert_equal true, report["prompt_failed"]
      assert_match(/blocked/, report["message"])
      assert_equal 1, executor.prompts.size
    end

    def test_blocked_prompt_result_is_not_erased_by_a_later_working_state
      executor = FakeExecutor.new(state: "working", pane_current: {"result" => {"workspace_id" => "ws1"}})
      def executor.agent_prompt(**args)
        @prompts << args
        FakePaneResult.new({"result" => {"type" => "agent_prompted", "agent" => {"agent_status" => "blocked"}}})
      end
      report = orchestrator(executor).call
      assert_equal true, report["prompt_failed"]
      assert_match(/blocked/, report["message"])
      assert_equal 1, executor.prompts.size
    end

    def test_malformed_prompt_acknowledgement_is_not_ready
      executor = FakeExecutor.new(state: "working", pane_current: {"result" => {"workspace_id" => "ws1"}})
      def executor.agent_prompt(**args)
        @prompts << args
        FakePaneResult.new({"result" => {"type" => "agent_prompted", "agent" => "invalid"}})
      end
      report = orchestrator(executor).call
      assert_equal true, report["prompt_failed"]
      assert_match(/did not confirm/, report["message"])
      assert_equal 1, executor.prompts.size
    end

    def test_initial_prompt_does_not_hide_an_agent_that_disappears
      executor = FakeExecutor.new(alive: false, pane_current: {"result" => {"workspace_id" => "ws1"}})
      report = orchestrator(executor).call
      assert_equal "started", report["status"]
      assert_equal true, report["prompt_failed"]
      assert_match(/unavailable/, report["message"])
      assert_equal 1, executor.prompts.size
    end

    def test_malformed_probe_after_a_prompt_preserves_the_started_session
      executor = FakeExecutor.new(pane_current: {"result" => {"workspace_id" => "ws1"}})
      def executor.agent_get(_pane) = FakePaneResult.new(nil)
      report = orchestrator(executor).call
      assert_equal "started", report["status"]
      assert_equal true, report["prompt_failed"]
      assert_match(/malformed agent response/, report["message"])
      assert_equal 1, executor.prompts.size
    end

    def test_a_done_reused_agent_is_not_prompted_again
      panes = [{"id" => "p7", "title" => "overseer-project", "cwd" => @root}]
      executor = FakeExecutor.new(panes: panes, state: "done",
        pane_current: {"result" => {"workspace_id" => "ws1"}})
      report = orchestrator(executor).call
      assert_equal true, report["prompt_failed"]
      assert_empty executor.prompts
    end

    def test_an_unclassifiable_reused_agent_stays_visibly_unconfirmed
      panes = [{"id" => "p7", "title" => "overseer-project", "cwd" => @root}]
      executor = FakeExecutor.new(panes: panes, state: "unknown",
        pane_current: {"result" => {"workspace_id" => "ws1"}})

      report = orchestrator(executor).call

      assert_equal "reused", report["status"]
      assert_equal true, report["prompt_failed"]
      assert_match(/could not\s+be verified/, report["message"])
      assert_empty executor.prompts, "an unknown-state agent is never prompted"
    end

    def test_malformed_agent_probe_never_replaces_or_prompts_the_existing_owner
      panes = [{"id" => "p7", "title" => "overseer-project", "cwd" => @root}]
      executor = FakeExecutor.new(panes: panes, pane_current: {"result" => {"workspace_id" => "ws1"}})
      def executor.agent_get(_pane) = FakePaneResult.new(nil)
      report = orchestrator(executor).call
      assert_equal "blocked", report["status"]
      assert_match(/malformed agent response/, report["message"])
      assert_empty executor.tabs
      assert_empty executor.prompts
    end

    def test_restart_after_an_uncertain_first_prompt_never_repeats_it
      panes = [{"id" => "p7", "title" => "overseer-project", "cwd" => @root}]
      executor = FakeExecutor.new(panes: panes, alive: false, pane_of_tab: "p7",
        pane_current: {"result" => {"workspace_id" => "ws1"}})
      # the boot's first prompt fails: live agent, no first turn
      failed = ExecutorWithFailingPrompt.new(executor)
      first = orchestrator(failed).call
      assert_equal "started", first["status"]
      assert_equal true, first["prompt_failed"]

      # A failed activity gate does not prove that input was not delivered.
      def executor.agent_get(_pane)
        FakePaneResult.new({"result" => {"agent" => {"agent_status" => "idle"}}})
      end
      second = orchestrator(executor).call

      assert_equal "reused", second["status"]
      assert_equal true, second["prompt_failed"]
      assert_equal 1, failed.shared_prompts.size + executor.prompts.size
    end

    # Delegates to the wrapped fake but fails every prompt delivery.
    class ExecutorWithFailingPrompt
      attr_reader :shared_prompts

      def initialize(inner)
        @inner = inner
        @shared_prompts = []
      end

      def agent_prompt(pane:, text:, wait: false, timeout_ms: nil, until_states: nil)
        @shared_prompts << {pane: pane, wait: wait}
        raise Ace::Herdr::CommandError, "prompt pipe closed"
      end

      def method_missing(name, *args, **kwargs, &block)
        @inner.respond_to?(name) ? @inner.public_send(name, *args, **kwargs, &block) : super
      end

      def respond_to_missing?(name, include_private = false)
        @inner.respond_to?(name, include_private) || super
      end
    end

    def test_installed_toolchain_never_uses_the_checkout_binstub
      # the project CONTAINS an ACE checkout with an executable binstub
      # (the reviewer's case a plain no-sources trial cannot detect)
      binstub = File.join(@root, "bin", "ace-nav")
      FileUtils.mkdir_p(File.dirname(binstub))
      File.write(binstub, "#!/bin/sh\n")
      File.chmod(0o755, binstub)

      seen = []
      nav_runner = ->(argv, _cwd) do
        seen << argv.first
        {"status" => "ok", "out" => "#{File.join(@root, "guide.md")}\n", "err" => ""}
      end
      installed_launcher = "/gems/3.4.5/bin/ace-nav"

      Ace::Support::Cli::Toolchain.stub :executable, installed_launcher do
        executor = FakeExecutor.new(pane_current: {"result" => {"workspace_id" => "ws1"}})
        evidence = Object.new
        def evidence.ready?(**) = true
        report = Ace::Overseer::Organisms::StartOrchestrator.new(
          config: @config, executor: executor, nav_runner: nav_runner, cwd: @root, eyes_evidence: evidence
        ).call

        assert_equal "started", report["status"], report.inspect
      end

      assert_equal [installed_launcher], seen
      refute seen.include?(binstub), "installed mode must never reach the checkout binstub"
    end

    def test_unavailable_installed_executable_blocks_the_start
      failing = ->(*_args) { raise Ace::Support::Cli::Toolchain::Error, "installed executable ace-nav unavailable" }
      executor = FakeExecutor.new(pane_current: {"result" => {"workspace_id" => "ws1"}})

      Ace::Support::Cli::Toolchain.stub :executable, failing do
        report = Ace::Overseer::Organisms::StartOrchestrator.new(
          config: @config, executor: executor, nav_runner: @nav_runner, cwd: @root
        ).call

        assert_equal "blocked", report["status"]
        assert_match(/cannot resolve the ace-nav executable/, report["message"])
      end
      assert_empty executor.tabs
    end

    def test_herdr_tab_list_failure_surfaces_as_blocked_naming_herdr
      executor = FakeExecutor.new(pane_current: {"result" => {"workspace_id" => "ws1"}})
      def executor.tab_list(workspace_id: nil)
        raise Ace::Herdr::CommandError, "herdr exited 1: socket closed"
      end

      report = orchestrator(executor).call

      assert_equal "blocked", report["status"]
      assert_match(/herdr failed while preparing the overseer session/, report["message"])

      # dry-run probes no herdr state, so a failing herdr cannot break it
      dry = orchestrator(executor).call(dry_run: true)
      assert_equal "dry_run", dry["status"]
    end

    def test_herdr_agent_probe_failure_surfaces_as_blocked_naming_herdr
      panes = [{"id" => "p7", "title" => "overseer-project", "cwd" => @root}]
      executor = FakeExecutor.new(panes: panes,
        pane_current: {"result" => {"workspace_id" => "ws1"}})
      def executor.agent_get(_pane)
        raise Ace::Herdr::CommandError, "agent probe failed"
      end

      report = orchestrator(executor).call

      assert_equal "blocked", report["status"]
      assert_match(/herdr failed while preparing the overseer session/, report["message"])
    end

    def test_prompt_failure_after_a_started_agent_is_reported_distinctly
      executor = FakeExecutor.new(pane_current: {"result" => {"workspace_id" => "ws1"}})
      def executor.agent_prompt(pane:, text:, wait: false, timeout_ms: nil, until_states: nil)
        super
        raise Ace::Herdr::CommandError, "prompt pipe closed"
      end

      report = orchestrator(executor).call

      assert_equal "started", report["status"],
        "a live, idle agent must never be reported as not started"
      assert_equal 1, executor.agent_started.size
      assert_equal true, report["prompt_failed"]
      assert_match(/first turn could not be confirmed delivered/, report["message"])
    end

    def test_live_owner_with_a_foreign_cwd_is_a_conflict_never_taken_over
      other = File.join(@dir, "other-project")
      FileUtils.mkdir_p(other)
      `git -C #{other.shellescape} init --quiet`
      panes = [{"id" => "p7", "title" => "overseer-project", "cwd" => other}]
      executor = FakeExecutor.new(panes: panes,
        pane_current: {"result" => {"workspace_id" => "ws1"}})

      report = orchestrator(executor).call

      assert_equal "blocked", report["status"]
      assert_match(/refusing to take over a foreign session/, report["message"])
      assert_empty executor.tabs
    end

    def test_dead_owner_is_replaced_with_the_new_identity_reported
      panes = [{"id" => "p7", "title" => "overseer-project", "cwd" => @root}]
      executor = FakeExecutor.new(panes: panes, alive: false, pane_of_tab: "p9",
        pane_current: {"result" => {"workspace_id" => "ws1"}})

      report = orchestrator(executor).call

      assert_equal "started", report["status"]
      assert_equal "p9", report["pane"]
      assert_equal "p7", report["replaced_pane"]
    end

    def test_unprepared_directory_without_start_configuration_blocks
      executor = FakeExecutor.new(pane_current: {"result" => {"workspace_id" => "ws1"}})

      report = orchestrator(executor, config: {}).call

      assert_equal "blocked", report["status"]
      assert_match(/lab topology could not be read/, report["message"])
      assert_empty executor.tabs
    end

    def test_directory_outside_any_repository_blocks
      outside = File.join(@dir, "plain")
      FileUtils.mkdir_p(outside)
      executor = FakeExecutor.new(pane_current: {"result" => {"workspace_id" => "ws1"}})

      report = orchestrator(executor, cwd: outside).call

      assert_equal "blocked", report["status"]
      assert_match(/cannot resolve the project root/, report["message"])
    end

    def test_dry_run_reports_the_plan_and_touches_nothing
      executor = FakeExecutor.new(pane_current: {"result" => {"workspace_id" => "ws1"}})

      report = orchestrator(executor).call(dry_run: true)

      assert_equal "dry_run", report["status"]
      assert_equal @root, report["root"]
      assert_equal "ovs", report["profile"]
      assert_empty executor.tabs
      assert_empty executor.agent_started
    end

    def test_subdirectory_and_worktree_resolve_to_the_same_owner
      subdir = File.join(@root, "app")
      FileUtils.mkdir_p(subdir)
      panes = [{"id" => "p7", "title" => "overseer-project", "cwd" => @root}]
      executor = FakeExecutor.new(panes: panes,
        pane_current: {"result" => {"workspace_id" => "ws1"}})

      report = orchestrator(executor, cwd: subdir).call

      assert_equal "reused", report["status"], "a subdirectory start must find the same owner"

      # a linked worktree of the same repository is the same project
      worktree = File.join(@dir, "linked-worktree")
      `git -C #{@root.shellescape} worktree add --quiet #{worktree.shellescape} 2>/dev/null`
      # a linked worktree carries a .git FILE pointing at the owner's repository
      skip "git worktree unavailable" unless File.exist?(File.join(worktree, ".git"))

      report = orchestrator(executor, cwd: worktree).call
      assert_equal "reused", report["status"]
      assert_equal @root, report["root"], "a worktree maps to the main project root"
    end

    def test_unresolvable_instructions_block_the_start
      executor = FakeExecutor.new(pane_current: {"result" => {"workspace_id" => "ws1"}})
      failing_nav = ->(_argv, _cwd) { {"status" => "exit 1", "out" => "", "err" => "nope"} }

      report = Ace::Overseer::Organisms::StartOrchestrator.new(
        config: @config, executor: executor, nav_runner: failing_nav, cwd: @root
      ).call

      assert_equal "blocked", report["status"]
      assert_match(/do not resolve through ace-nav/, report["message"])
      assert_empty executor.tabs
    end
  end
end
