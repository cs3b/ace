# frozen_string_literal: true

require "shellwords"
require "securerandom"
require "ace/coworker/molecules/execution_binding"
require "ace/herdr"
require "ace/herdr/atoms/native_agent_session"
require "ace/llm"
require_relative "session_environment"
require_relative "manager_operations"
require_relative "eyes_readiness"

module Ace::Overseer::Molecules
  # Start and retire a real executor using the existing commission document.
  # A recorded uncertain start is a blocker, never permission to duplicate it.
  # Managed recovery (`recovery: true`) lets an honestly-failed assignment
  # whose blocker was resolved re-enter on the SAME assignment with a
  # replacement executor: eligibility is verified against the assignment
  # snapshot's own recovery truth (failed state + pending linked retry
  # recorded by the assignment owner), a retired prior receipt is cleared,
  # and the launch goes through the same fully seeded session environment
  # as any first launch. Failed history is never rewritten and no second
  # executor is started while any receipt is live.
  #
  # Every path that starts or prompts an executor (first launch, dead-executor
  # resume, terminal replacement, reuse of a live receipt) first applies the
  # versioned project model policy of the target worktree (llm.policy, owned
  # by ace-llm ModelPolicy): the worktree's llm configuration must be exactly
  # the policy and the resolved launch model must be the policy model. A
  # checkout that predates the policy is refused, never grandfathered; the
  # refusal precedes any credential, environment or subprocess.
  class CoworkerLauncher
    DEFAULT_POLICY_LOADER = ->(root) { Ace::LLM::Molecules::ModelPolicy.load(root: root) }

    def initialize(executor: Ace::Herdr::Molecules::HerdrExecutor.new, env: ENV,
      environment: nil, bindings: Ace::Coworker::Molecules::ExecutionBinding.new,
      brief_factory: nil, readiness: nil, eyes: nil, root_resolver: nil,
      policy_loader: DEFAULT_POLICY_LOADER,
      process_identity: Ace::Runtime::Molecules::ProcessIdentity.new,
      identity_timeout: 10, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }, sleeper: ->(seconds) { sleep(seconds) })
      @identity_timeout, @clock, @sleeper = identity_timeout, clock, sleeper
      @executor, @env, @bindings = executor, env, bindings
      @process_identity = process_identity
      @environment = environment || SessionEnvironment.new(env: env)
      @brief_factory = brief_factory || ->(root, path) { Ace::Coworker::Organisms::StartOrchestrator.new(project_root: root).call(config_path: path) }
      @readiness = readiness || method(:check_eyes!)
      @eyes = eyes || EyesReadiness.new
      @root_resolver = root_resolver || ProjectRootResolver.new
      @policy_loader = policy_loader
    end

    def ready!
      @readiness.call
    end

    def recipient
      context = coordinator_context
      path = File.join(context.fetch(:root), ".ace-local/overseer/eyes.json")
      data = JSON.parse(File.read(path))
      value = data.is_a?(Hash) && data["recipient"]
      unless value.is_a?(String) && !value.strip.empty? && !value.match?(/[[:space:][:cntrl:]]/)
        raise Ace::Overseer::Error, "coordinator eyes recipient is unavailable"
      end
      value
    rescue JSON::ParserError, SystemCallError
      raise Ace::Overseer::Error, "coordinator eyes recipient is unavailable"
    end

    def call(worktree_path:, config_path:, recovery: false)
      ready!
      path = File.expand_path(config_path, worktree_path)
      brief = @brief_factory.call(worktree_path, path)
      owner = ManagerOperations.guard!(config: brief.config, worktree_path: worktree_path)
      if owner && WorkerLease::ROLES.include?(brief.config.role)
        executor_policy(worktree_path)
        worker = WorkerLease.current
        if worker && @env["ACE_TOOLCHAIN"] != "installed"
          raise Ace::Overseer::Error, "worker lease requires the installed runtime"
        end
      end
      @bindings.with_lock(path) do |document, save|
        unless document["assignment"] == brief.config.assignment && document["role"] == brief.config.role &&
            document["task"] == brief.config.task
          raise Ace::Overseer::Error, "executor commission changed during validation"
        end
        snapshot = brief.assignment_snapshot
        # Managed recovery: only an assignment the owner marked eligible
        # (failed state + pending linked retry of a failed step) may
        # re-enter with a replacement executor on the SAME assignment.
        # The caller flag alone is never sufficient.
        recovery_launch = recovery && recovery_eligible_snapshot?(snapshot)
        if document["execution"]
          execution = document.fetch("execution")
          if @env["ACE_TOOLCHAIN"] == "installed" && SessionEnvironment::MANAGED.include?(brief.config.role) &&
              execution["state"] != "retired"
            worker&.activate!(owner, brief.config, worktree_path, existing: execution)
            @environment.verify_isolation!(execution, worktree_path, brief.config.role, brief.config.assignment)
          end
          if %w[resuming resumed].include?(execution["state"])
            next finish_resume(execution, brief, worktree_path, save)
          end
          if %w[launching started].include?(execution["state"])
            unless %w[paused empty].include?(snapshot&.state.to_s)
              raise Ace::Overseer::Error, "unconfirmed executor already has assignment activity"
            end
            if recover_unprompted(execution, worktree_path, save)
              next submit_prompt(execution, brief, worktree_path, save)
            end
            document.delete("execution")
            save.call
          elsif execution["state"] == "retired"
            # The recorded reconciliation requirement is satisfied by the
            # owner's pending linked retry on this same assignment.
            unless recovery_launch
              raise Ace::Overseer::Error, "recorded executor is retired; reconcile the assignment before starting another"
            end
            document.delete("execution")
            save.call
          else
            # Managed recovery replaces an ENDED executor (retired or
            # absent receipt). A still-running receipt means the prior
            # executor is live: silently reusing it would no-op the
            # recovery (the retry would never be dispatched), so the
            # manager reconciles it first via process-reports/retire.
            if recovery_launch && execution["state"] == "running"
              raise Ace::Overseer::Error, "recorded executor is still running; retire it via process-reports before managed recovery"
            end
            next reuse(execution, brief, worktree_path, save)
          end
        end
        unless %w[paused empty].include?(snapshot&.state.to_s) || recovery_launch
          raise Ace::Overseer::Error, "unbound assignment is not ready for a new executor"
        end
        Dir.glob(File.join(File.dirname(path), "*.yml")).each do |other_path|
          next if other_path == path
          other = YAML.safe_load_file(other_path, permitted_classes: [Date, Time], aliases: false)
          if other.is_a?(Hash) && other.key?("execution") &&
              (!other["execution"].is_a?(Hash) || other.dig("execution", "state") != "retired")
            raise Ace::Overseer::Error, "another executor has not been retired from this worktree"
          end
        end
        name = "coworker-#{brief.config.assignment}"
        execution = {"agent" => name, "assignment" => brief.config.assignment,
          "role" => brief.config.role, "state" => "launching"}
        execution["recovery"] = true if recovery_launch
        activate = -> { execution["lease"] = worker.activate!(owner, brief.config, worktree_path) } if worker
        with_executor_environment(brief, worktree_path, activate: activate) do |file, directory, args|
          document["execution"] = execution
          execution["credentials_directory"] = directory if directory
          save.call
          dispatcher = Ace::Herdr::Organisms::Dispatcher.from_config(executor: @executor)
          result = dispatcher.dispatch(label: name, prompt: "", kind: "pi", cwd: worktree_path,
            env_file: file, args: Array(args) + ["--append-system-prompt", brief.instructions_source])
          execution.merge!(result.to_h).merge!("state" => "started")
          save.call # Preserve the native receipt before asynchronous session publication.
          pane = pane_identity(execution.fetch("pane"))
          execution["terminal_id"] = pane.fetch("terminal_id")
          save.call
          execution["agent_session"] = await_session(execution)
          save.call
        end
        submit_prompt(execution, brief, worktree_path, save)
      end
    rescue Ace::Coworker::Error, Ace::Herdr::ExecutorError => e
      raise Ace::Overseer::Error, "executor launch blocked: #{e.message}"
    rescue Ace::LLM::PolicyViolation => e
      raise Ace::Overseer::Error, "executor launch refused: #{e.message}"
    end

    def retire(worktree_path:, assignment:)
      paths = Dir.glob(File.join(worktree_path, Ace::Coworker::Organisms::StartConfigWriter::PREPARE_DIR, "*.yml"))
      paths.each do |path|
        @bindings.with_lock(path) do |document, save|
          next unless document["assignment"] == assignment
          execution = document["execution"]
          next unless execution
          next if execution["state"] == "retired"
          worker = if execution["lease"]
            owner = WorkerLease.current
            raise Ace::Overseer::Error, "worker lease owner unavailable" unless owner
            owner.preflight_retirement!(execution)
            owner
          end
          begin
            pane = pane_identity(execution.fetch("pane"))
            unless same_executor?(pane, execution)
              raise Ace::Overseer::Error, "executor terminal changed; retirement refused"
            end
            execution["state"] = "retiring"
            save.call
            @executor.pane_close(execution.fetch("pane"))
            if execution["lease"]
              pane_identity(execution.fetch("pane"))
              raise Ace::Overseer::Error, "worker closure unconfirmed"
            end
          rescue Ace::Herdr::PaneNotFoundError
            # The native owner positively confirms that this panel is gone.
          end
          persist = lambda do
            SessionEnvironment.cleanup(execution["credentials_directory"])
            execution.delete("credentials_directory")
            execution["state"] = "retired"
            save.call
          end
          if worker
            worker.revoke!(execution: execution.merge("state" => "retiring"), &persist)
          else
            persist.call
          end
        end
      end
    end

    private

    # The snapshot's own recovery truth (state failed + pending linked
    # retry recorded by the assignment owner) — never the caller flag
    # alone. Snapshots without recovery data (older payloads, test
    # doubles) are simply not eligible.
    def recovery_eligible_snapshot?(snapshot)
      return false unless snapshot
      return false unless snapshot.respond_to?(:recovery)

      snapshot.recovery == true && snapshot.state.to_s == "failed"
    end

    # The policy of the target worktree, verified before any executor is
    # started or prompted in it: the worktree's own versioned llm
    # configuration must be exactly the declared policy (no grandfathering of
    # a branch that predates it).
    def executor_policy(worktree_path)
      @policy_loader.call(worktree_path).require!.verify_project!
    end

    # The one environment seam for every executor start: the policy is
    # verified first, then the resolved launch model (installed runtime) is
    # verified before a credential directory exists, and the session always
    # starts with explicit policy-model arguments.
    def with_executor_environment(brief, worktree_path, activate: nil)
      policy = executor_policy(worktree_path)
      # A managed lease must exist before the isolated environment is built,
      # but cannot be issued until both policy and runtime have been verified.
      verify = lambda do |provider:, model:|
        policy.verify_launch!(provider: provider, model: model)
        activate&.call
      end
      @environment.with_environment(root: worktree_path, role: brief.config.role,
        assignment: brief.config.assignment, verify: verify) do |file, directory, args|
        yield file, directory, policy.launch_arguments(args)
      end
    end

    def submit_prompt(execution, brief, worktree_path, save)
      # A reused or resumed executor is prompted only in a worktree whose
      # policy is the declared one; the refusal precedes any input.
      executor_policy(worktree_path)
      owner = @executor.agent_get(execution.fetch("pane")).parsed_json&.dig("result", "agent")
      unless owner.is_a?(Hash) && owner["name"] == execution["agent"] && owner["cwd"] == worktree_path &&
          owner["interactive_ready"] == true && owner["agent_status"] == "idle" && same_executor?(owner, execution)
        raise Ace::Overseer::Error, "first prompt requires the expected idle executor"
      end
      # A crash after input reaches Pi must never repeat the commission.
      execution["state"] = "prompting"
      save.call
      prompt = "#{brief.config.start_prompt}\n\n#{Ace::Coworker::Atoms::BriefFormatter.format_table(brief)}"
      @executor.agent_prompt(pane: execution.fetch("pane"), text: prompt)
      execution["state"] = "running"
      save.call
      execution.reject { |key, _| key == "credentials_directory" }.merge("reused" => false)
    end

    def await_session(execution)
      deadline = @clock.call + @identity_timeout
      loop do
        pane = pane_identity(execution.fetch("pane"))
        unless pane["terminal_id"] == execution.fetch("terminal_id")
          raise Ace::Overseer::Error, "executor terminal changed before session publication"
        end
        identity = Ace::Herdr::Atoms::NativeAgentSession.normalize(pane["agent_session"], agent: "pi")
        if identity
          raw = pane["agent_session"]
          verify_session_path!(execution, raw)
          execution["session_path"] = raw["value"] if raw.is_a?(Hash) && raw["kind"] == "path"
          return identity
        end
        raise Ace::Overseer::Error, "native executor session identity is unavailable; retry the same handoff" if @clock.call >= deadline
        @sleeper.call(0.2)
      end
    end

    def recover_unprompted(execution, worktree_path, save)
      row = @executor.agent_get(execution["pane"] || execution.fetch("agent")).parsed_json&.dig("result", "agent")
      unless row.is_a?(Hash) && row["name"] == execution["agent"] &&
          row["cwd"] == worktree_path && row["agent_status"] == "idle" &&
          row["interactive_ready"] == true && row["pane_id"] && row["terminal_id"]
        raise Ace::Overseer::Error, "unconfirmed launch is not the expected idle executor"
      end
      if row["launch_pending"] || (execution["pane"] && row["pane_id"] != execution["pane"]) ||
          (execution["terminal_id"] && execution["terminal_id"] != row["terminal_id"])
        raise Ace::Overseer::Error, "executor terminal changed before recovery"
      end
      identity = session_identity(row)
      verify_session_path!(execution, row.fetch("agent_session"))
      if execution["agent_session"] && execution["agent_session"] != identity
        raise Ace::Overseer::Error, "executor session changed before recovery"
      end
      # Without a saved Pi identity, bind only the unique private session
      # directory allocated for this dispatch, never an arbitrary same-name pane.
      unless execution["agent_session"]
        directory = execution["credentials_directory"]
        native_session = row.fetch("agent_session")
        unless directory && native_session["kind"] == "path" && native_session["value"].start_with?("#{directory}/sessions/")
          raise Ace::Overseer::Error, "unconfirmed launch has no matching session provenance"
        end
      end
      execution.merge!("pane" => row["pane_id"], "terminal_id" => row["terminal_id"],
        "agent_session" => identity, "state" => "started")
      raw = row["agent_session"]
      execution["session_path"] = raw["value"] if raw.is_a?(Hash) && raw["kind"] == "path"
      save.call
      true
    rescue Ace::Herdr::AgentNotFoundError
      retire_unstarted(execution, worktree_path, save)
      false
    end

    # A refused launch can leave only an allocated shell. Close that exact
    # native terminal before retrying the same assignment, so queued input
    # cannot later start a second worker. Unknown/active evidence stays blocked.
    def retire_unstarted(execution, worktree_path, save)
      raise Ace::Overseer::Error, "started executor cannot be discarded" unless execution["state"] == "launching" && !execution["agent_session"]
      directory = execution["credentials_directory"]
      unless directory && File.directory?(directory) && !File.symlink?(directory) && Dir.glob(File.join(directory, "sessions", "**", "*.jsonl")).empty?
        raise Ace::Overseer::Error, "unconfirmed launch has session evidence; inspect before retrying"
      end
      target = execution["unstarted_retirement"]
      unless target
        tabs = @executor.tab_list.parsed_json&.dig("result", "tabs")
        panes = @executor.pane_list.parsed_json&.dig("result", "panes")
        unless tabs.is_a?(Array) && panes.is_a?(Array) && (tabs + panes).all? { |row| row.is_a?(Hash) }
          raise Ace::Overseer::Error, "unstarted executor inventory is unavailable"
        end
        matching_tabs = tabs.select { |row| row["label"] == execution["agent"] }
        matching = matching_tabs.one? ? panes.select { |row| row["tab_id"] == matching_tabs.first["tab_id"] } : []
        row = matching.one? && matching.first
        unless row && row["cwd"] == worktree_path && row["pane_id"] && row["terminal_id"] && !row["launch_pending"] && !row["agent"] && !row["agent_session"]
          raise Ace::Overseer::Error, "unstarted executor shell is missing or ambiguous"
        end
        target = row.slice("pane_id", "terminal_id")
        execution["unstarted_retirement"] = target
        save.call
      end
      begin
        row = pane_identity(target.fetch("pane_id"))
        info = @executor.pane_process_info(target.fetch("pane_id")).parsed_json&.dig("result", "process_info")
        unless row["terminal_id"] == target["terminal_id"] && row["cwd"] == worktree_path &&
            !row["launch_pending"] && !row["agent"] && !row["agent_session"] && shell_only?(info, target["pane_id"])
          raise Ace::Overseer::Error, "unstarted executor terminal changed or is active"
        end
        identity = @process_identity.capture(info.fetch("shell_pid"))
        unless identity && (!target["process_identity"] || target["process_identity"] == identity)
          raise Ace::Overseer::Error, "unstarted executor process identity is unavailable or changed"
        end
        members = @process_identity.session_members(info.fetch("shell_pid"))
        unless members.is_a?(Array) && members.include?(info.fetch("shell_pid"))
          raise Ace::Overseer::Error, "unstarted executor OS session is unavailable"
        end
        target["process_identity"] = identity
        save.call
        @executor.pane_close(target.fetch("pane_id"))
        pane_identity(target.fetch("pane_id"))
        raise Ace::Overseer::Error, "unstarted executor closure is unconfirmed"
      rescue Ace::Herdr::PaneNotFoundError
        # The native owner confirms destruction of the recorded terminal.
      end
      unless @process_identity.generation_status(target["process_identity"])["liveness"] == "ended" &&
          @process_identity.session_members(target.dig("process_identity", "pid")) == []
        raise Ace::Overseer::Error, "unstarted executor process termination is unconfirmed"
      end
      SessionEnvironment.cleanup(directory)
    end

    def reuse(execution, brief, worktree_path, save)
      unless execution["state"] == "running"
        raise Ace::Overseer::Error, "executor start is unconfirmed; inspect the recorded assignment before retrying"
      end
      # A live receipt is reused only in a worktree whose policy is the
      # declared one: a non-policy checkout is held, not continued.
      executor_policy(worktree_path)
      pane = pane_identity(execution.fetch("pane"))
      unless pane["terminal_id"] == execution["terminal_id"]
        raise Ace::Overseer::Error, "recorded executor terminal no longer matches"
      end
      begin
        agent = @executor.agent_get(execution.fetch("pane")).parsed_json&.dig("result", "agent")
      rescue Ace::Herdr::AgentNotFoundError
        return resume_dead(execution, brief, worktree_path, pane, save)
      end
      if retained_shell?(agent, execution, worktree_path)
        return resume_dead(execution, brief, worktree_path, pane, save)
      end
      unless agent.is_a?(Hash) && agent["interactive_ready"] == true && same_executor?(agent, execution) &&
          agent["name"] == execution["agent"] && agent["cwd"] == worktree_path
        raise Ace::Overseer::Error, "recorded executor is not a live interactive agent"
      end
      execution.reject { |key, _| key == "credentials_directory" }.merge("reused" => true)
    end

    # Herdr 0.9.3 retains a terminal's name after Pi exits. Its idle
    # status alone proves neither process death nor a reusable session.
    def retained_shell?(agent, execution, worktree_path)
      agent.is_a?(Hash) && !agent["launch_pending"] && !agent["agent"] && !agent["agent_session"] &&
        agent["pane_id"] == execution["pane"] && agent["terminal_id"] == execution["terminal_id"] &&
        agent["cwd"] == worktree_path && agent["name"] == execution["agent"]
    end

    def resume_dead(execution, brief, worktree_path, pane, save)
      unless brief.assignment_snapshot&.state.to_s == "running" && pane["cwd"] == worktree_path
        raise Ace::Overseer::Error, "dead executor recovery requires its running assignment and original directory"
      end
      # The worktree policy is verified before the prior credentials are
      # cleaned or a transcript is read: a refusal leaves the receipt as is.
      executor_policy(worktree_path)
      shell = confirmed_resume_shell(execution, worktree_path)
      if shell["agent"] || shell["agent_session"] || shell["launch_pending"] || !replacement_matches(execution, worktree_path, allow_shell: true).empty?
        raise Ace::Overseer::Error, "original executor absence is unconfirmed"
      end
      transcript = resume_transcript(execution, worktree_path)
      SessionEnvironment.cleanup(execution["credentials_directory"])
      with_executor_environment(brief, worktree_path) do |file, directory, args|
        # A fresh native name avoids the old terminal reservation. Persist
        # it before start so a lost response can only adopt this attempt.
        execution.merge!("previous_agent" => execution.fetch("agent"), "agent" => "coworker-r-#{SecureRandom.hex(10)}",
          "state" => "resuming", "resume_transcript" => transcript, "native_start_confirmed" => false,
          "credentials_directory" => directory)
        save.call # An uncertain native start must be inspected, never repeated.
        @executor.agent_start(name: execution.fetch("agent"), kind: "pi", pane: execution.fetch("pane"),
          timeout_ms: 60_000, env_file: file,
          args: Array(args) + ["--session", transcript, "--append-system-prompt", brief.instructions_source])
        execution["native_start_confirmed"] = true
        save.call
        identity = await_session(execution)
        raise Ace::Overseer::Error, "resumed executor session changed" unless identity == execution["agent_session"]
        execution["state"] = "resumed"
        save.call
      end
      finish_resume(execution, brief, worktree_path, save)
    end

    def finish_resume(execution, brief, worktree_path, save)
      raise Ace::Overseer::Error, "resumed assignment is no longer running" unless brief.assignment_snapshot&.state.to_s == "running"
      if execution["replacement_pending"]
        recover_replacement(execution, worktree_path, save)
      end
      begin
        agent = @executor.agent_get(execution.fetch("pane")).parsed_json&.dig("result", "agent")
      rescue Ace::Herdr::AgentNotFoundError
        raise unless execution["state"] == "resuming"
        unless execution["native_start_confirmed"] == true
          raise Ace::Overseer::Error, "resume start is uncertain; inspect the native launch before retrying"
        end
        pane = pane_identity(execution.fetch("pane"))
        if pane["terminal_id"] != execution["terminal_id"]
          return replace_resume_terminal(execution, brief, worktree_path, pane, save)
        end
        return resume_dead(execution, brief, worktree_path, pane, save)
      end
      # A retained old name can still be visible while the new native
      # start is pending. Never send another start on that evidence.
      unless agent.is_a?(Hash) && same_executor?(agent, execution) && agent["cwd"] == worktree_path &&
          agent["name"] == execution["agent"] && agent["interactive_ready"] == true && %w[idle done].include?(agent["agent_status"])
        raise Ace::Overseer::Error, "resumed executor is not the expected idle session; inspect before retrying"
      end
      # The resumed session is prompted only in a worktree whose policy is
      # the declared one; the refusal precedes any input.
      executor_policy(worktree_path)
      # The SDK can rewrite a transcript during startup. Check the actual
      # header again after native readiness, including terminal replacement.
      resume_transcript(execution, worktree_path)
      execution["state"] = "resume_prompting"
      save.call
      @executor.agent_prompt(pane: execution.fetch("pane"), text:
        "Continue the existing assignment #{brief.config.assignment} after process interruption. " \
        "Read its current owner state and preserved reports; resume unfinished work only. " \
        "Do not repeat completed effects or create a replacement assignment. " \
        "Use ace-coworker resume --config #{Shellwords.escape(brief.config.source_path)} to assess continuation.")
      execution["state"] = "running"
      save.call
      execution.reject { |key, _| key == "credentials_directory" }.merge("reused" => true, "resumed" => true)
    end

    # Herdr can retain an unrelated session after its terminal disappears.
    # Require explicit absence from the native owner. Never mutate history.
    def unrelated_history?(row, execution, root)
      return false unless row.is_a?(Hash) && row["agent_status"] == "unknown" &&
        !row.key?("agent") && !row.key?("interactive_ready") && !row["launch_pending"] &&
        %w[name terminal_id pane_id cwd].all? { |key| row[key].is_a?(String) && !row[key].empty? }
      return false if [execution["agent"], execution["previous_agent"], "coworker-#{execution['assignment']}"].include?(row["name"]) ||
        row["pane_id"] == execution["pane"] || row["terminal_id"] == execution["terminal_id"] ||
        row["cwd"] == root
      ref = row["agent_session"]
      identity = Ace::Herdr::Atoms::NativeAgentSession.normalize(ref, agent: "pi")
      return false unless identity && ref["kind"] == "path" && identity != execution["agent_session"]

      @executor.pane_process_info(row["pane_id"])
      false
    rescue Ace::Herdr::PaneNotFoundError
      true
    end

    def resume_inventory(execution, root:, allow_shell:)
      rows = @executor.agent_list.parsed_json&.dig("result", "agents")
      if rows.is_a?(Array)
        rows = rows.reject do |row|
          (allow_shell && retained_shell?(row, execution, root)) || unrelated_history?(row, execution, root)
        end
      end
      unless rows.is_a?(Array) && rows.all? { |row| row.is_a?(Hash) && row["name"].is_a?(String) && row["pane_id"].is_a?(String) &&
          Ace::Herdr::Atoms::NativeAgentSession.normalize(row["agent_session"], agent: row["agent"]) }
        raise Ace::Overseer::Error, "native executor inventory is incomplete"
      end
      rows
    end

    def replacement_matches(execution, root, allow_shell: false)
      resume_inventory(execution, root: root, allow_shell: allow_shell).select do |row|
        row["name"] == execution["agent"] ||
          Ace::Herdr::Atoms::NativeAgentSession.normalize(row["agent_session"], agent: "pi") == execution["agent_session"]
      end
    end

    def recover_replacement(execution, worktree_path, save)
      rows = replacement_matches(execution, worktree_path)
      row = rows.one? && rows.first
      unless row && row["name"] == execution["agent"] && row["cwd"] == worktree_path && row["terminal_id"] &&
          row["interactive_ready"] == true && %w[idle done].include?(row["agent_status"]) && session_identity(row) == execution["agent_session"]
        raise Ace::Overseer::Error, "replacement resume is unconfirmed; inspect before retrying"
      end
      verify_session_path!(execution, row.fetch("agent_session"))
      execution.merge!("pane" => row["pane_id"], "terminal_id" => row["terminal_id"])
      execution.delete("replacement_pending")
      save.call
    end

    def replace_resume_terminal(execution, brief, worktree_path, pane, save)
      executor_policy(worktree_path)
      transcript = resume_transcript(execution, worktree_path)
      info = @executor.pane_process_info(execution.fetch("pane")).parsed_json&.dig("result", "process_info")
      unless !pane["launch_pending"] && !pane["agent"] && !pane["agent_session"] && pane["cwd"] == worktree_path && shell_only?(info, execution["pane"]) && replacement_matches(execution, worktree_path).empty?
        raise Ace::Overseer::Error, "old executor absence is unconfirmed; replacement refused"
      end
      # A native live handoff may replace terminal identity. Never send input
      # to or close that old pane; resume the same Pi transcript in a new pane.
      SessionEnvironment.cleanup(execution["credentials_directory"])
      with_executor_environment(brief, worktree_path) do |file, directory, args|
        execution["previous_terminal"] = execution.slice("pane", "terminal_id")
        execution.merge!("replacement_pending" => true, "credentials_directory" => directory, "resume_transcript" => transcript)
        save.call
        dispatcher = Ace::Herdr::Organisms::Dispatcher.from_config(executor: @executor)
        result = dispatcher.dispatch(label: execution.fetch("agent"), prompt: "", kind: "pi", cwd: worktree_path,
          workspace_id: execution["workspace"], env_file: file,
          args: Array(args) + ["--session", transcript, "--append-system-prompt", brief.instructions_source])
        execution.merge!(result.to_h)
        execution["terminal_id"] = pane_identity(execution.fetch("pane")).fetch("terminal_id")
        save.call
        identity = await_session(execution)
        raise Ace::Overseer::Error, "replacement executor session changed" unless identity == execution["agent_session"]
        execution.delete("replacement_pending")
        save.call
      end
      finish_resume(execution, brief, worktree_path, save)
    end

    def shell_only?(info, pane)
      info.is_a?(Hash) && info["pane_id"] == pane && info["shell_pid"].is_a?(Integer) && info["shell_pid"].positive? &&
        info["foreground_process_group_id"] == info["shell_pid"] && info["foreground_processes"].is_a?(Array) &&
        info["foreground_processes"].length == 1 && info["foreground_processes"].first.is_a?(Hash) &&
        info["foreground_processes"].first["pid"] == info["shell_pid"]
    end

    def confirmed_resume_shell(execution, worktree_path)
      pane = pane_identity(execution.fetch("pane"))
      info = @executor.pane_process_info(execution.fetch("pane")).parsed_json&.dig("result", "process_info")
      unless info.is_a?(Hash) && pane["terminal_id"] == execution["terminal_id"] && pane["cwd"] == worktree_path &&
          info["pane_id"] == execution["pane"] && info.dig("guarded_prompt_origin", "terminal_id") == execution["terminal_id"] &&
          info["guarded_prompt"] == true && info["guarded_input_drain"] == true &&
          shell_only?(info, execution["pane"])
        raise Ace::Overseer::Error, "failed resume has no confirmed original shell; inspect before retrying"
      end
      pane
    end

    def resume_transcript(execution, worktree_path)
      candidates = if execution["resume_transcript"]
        [execution.fetch("resume_transcript")]
      else
        directory = execution["credentials_directory"]
        raise Ace::Overseer::Error, "executor has no private session directory" unless directory
        Dir.glob(File.join(directory, "sessions", "**", "*.jsonl")).select do |path|
          Ace::Herdr::Atoms::NativeAgentSession.normalize({"agent" => "pi", "kind" => "path", "value" => path}, agent: "pi") == execution["agent_session"]
        end
      end
      raise Ace::Overseer::Error, "executor transcript is missing or ambiguous" unless candidates.length == 1
      path = candidates.first
      verify_session_path!(execution, {"kind" => "path", "value" => path})
      raise Ace::Overseer::Error, "executor transcript is not a regular file" unless File.file?(path) && !File.symlink?(path)
      header = File.open(path) { |file| JSON.parse(file.readline) }
      unless header["type"] == "session" && header["id"] == execution.dig("agent_session", "value") && header["cwd"] == worktree_path
        raise Ace::Overseer::Error, "executor transcript identity does not match"
      end
      path
    rescue JSON::ParserError, EOFError, SystemCallError
      raise Ace::Overseer::Error, "executor transcript is unavailable or invalid"
    end

    def pane_identity(pane)
      reply = @executor.pane_get(pane).parsed_json
      row = reply&.dig("result", "pane")
      unless row.is_a?(Hash) && row["pane_id"] == pane && row["terminal_id"]
        raise Ace::Overseer::Error, "native executor identity is unavailable"
      end
      row
    end

    def session_identity(pane)
      identity = Ace::Herdr::Atoms::NativeAgentSession.normalize(pane["agent_session"], agent: "pi")
      raise Ace::Overseer::Error, "native executor session identity is unavailable" unless identity
      identity
    end

    def verify_session_path!(execution, raw)
      if @env["ACE_TOOLCHAIN"] == "installed" && SessionEnvironment::MANAGED.include?(execution["role"])
        directory = execution["resume_transcript"] ? File.dirname(execution.fetch("resume_transcript"), 3) : execution["credentials_directory"]
        path = raw["value"]
        unless directory && raw["kind"] == "path" && path.is_a?(String) &&
            path.start_with?("#{directory}/sessions/") && File.expand_path(path) == path &&
            SessionEnvironment.reserved_session(directory) == path
          raise Ace::Overseer::Error, "installed executor session is outside its private directory"
        end
      end
      [execution["session_path"], execution["resume_transcript"]].compact.each do |expected|
        unless raw["kind"] == "path" && raw["value"] == expected
          raise Ace::Overseer::Error, "native executor transcript changed"
        end
      end
    end

    def same_executor?(pane, execution)
      verify_session_path!(execution, pane["agent_session"] || {})
      !pane["launch_pending"] && pane["agent"] == "pi" && pane["pane_id"] == execution["pane"] && pane["terminal_id"] == execution["terminal_id"] &&
        session_identity(pane) == execution["agent_session"]
    end

    def check_eyes!
      context = coordinator_context
      sources = Ace::Overseer::Atoms::ObservationSources::REQUIRED.dup
      sources << Ace::Overseer::Atoms::ObservationSources::PROJECT_SESSIONS if context[:scope] == "lab"
      unless @eyes.ready?(pane: context[:pane], root: context[:root],
          prompt: Ace::Overseer::Atoms::StartContract::FIRST_TURN_PROMPT, required_sources: sources)
        raise Ace::Overseer::Error, "delegation requires the coordinator's active eyes"
      end
      true
    end

    def coordinator_context
      pane = @env["HERDR_PANE_ID"] || @env["HERDR_PANE"]
      raise Ace::Overseer::Error, "coordinator native pane is unavailable" if pane.to_s.empty?
      row = pane_identity(pane)
      cwd = row["cwd"]
      unless cwd.is_a?(String) && cwd.start_with?("/")
        raise Ace::Overseer::Error, "coordinator working directory is unavailable"
      end
      root = @root_resolver.resolve(cwd: cwd)
      config_path = File.join(root, ".ace/overseer/config.yml")
      config = File.file?(config_path) ? YAML.safe_load_file(config_path, permitted_classes: [Date], aliases: true) : {}
      scope = config.is_a?(Hash) ? config.dig("start", "scope") || "lab" : nil
      raise Ace::Overseer::Error, "coordinator scope is invalid" unless %w[lab project].include?(scope)
      {root: root, pane: pane, scope: scope}
    rescue Psych::Exception, SystemCallError, TypeError
      raise Ace::Overseer::Error, "coordinator configuration is unavailable"
    end
  end
end
