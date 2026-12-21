# frozen_string_literal: true

require_relative "../atoms/start_contract"
require_relative "../atoms/observation_sources"
require_relative "../molecules/project_root_resolver"
require "pathname"
require_relative "../molecules/project_bundle"
require_relative "../molecules/eyes_readiness"
require_relative "../molecules/eyes_configuration"
require_relative "../molecules/session_environment"
require "ace/herdr"
require "ace/herdr/molecules/installed_pi_extensions"
require "ace/lab"
require "ace/support/cli/toolchain"
require "json"
require "digest"
require "securerandom"
require "open3"

module Ace
  module Overseer
    module Organisms
      # `ace-overseer start` boots the Lab in the calling Herdr terminal,
      # or starts/reuses configured project sessions. Missing start config
      # uses the packaged bootstrap profile so the coordinator can configure
      # itself. Explicit malformed configuration remains a blocked start.
      #
      # Session identity is Herdr's: the tab/pane label
      # `overseer-<project>` derives from the canonical repository root
      # (subdirectory, symlink and worktree of one repository are the
      # SAME owner, so a worktree never spawns a second whole-project
      # overseer). A live owner pane is REUSED; a live pane with a
      # conflicting cwd is a conflict (never taken over); a dead pane is
      # replaced with a new identity reported in the result. The agent
      # boots with the packaged guide as standing instructions — the
      # overseer coordinates and delegates, it never substitutes for a
      # missing coworker.
      class StartOrchestrator
        AGENT_NAME = "ace-overseer"
        START_TIMEOUT_MS = 60_000
        # Bounds the --wait activity gate on the first-turn prompt: the
        # turn must BEGIN within this window (herdr enforces its own
        # 5s activity observation inside the wait).
        FIRST_TURN_TIMEOUT_MS = 120_000
        # Workspace display names are separate from session identities.
        # `overseer` belongs to the Lab; project spaces use topology ids.
        LAB_SPACE_TITLE = "overseer"
        # `herdr agent start` success only means the interactive agent is
        # READY for input — the session begins its first turn when this
        # prompt arrives, exactly as the standing instructions' "First
        # turn after start" section describes (state read, /eyes arming).


        attr_reader :cwd

        # @param config [Hash, nil] resolved overseer config (defaults
        #   to Ace::Overseer.config)
        # @param executor [HerdrExecutor, nil] herdr seam
        # @param root_resolver [ProjectRootResolver, nil]
        # @param nav_runner [Proc, nil] (argv, cwd) runner seam for
        #   resolving wfi:// instructions through ace-nav
        # @param workspace [String, nil] explicit herdr workspace id for
        #   the session; used verbatim by boot_session
        # @param workspace_factory [Proc, nil] label -> workspace id
        #   seam; the lab scope passes one so each project boots in its
        #   OWN space instead of the caller's ambient workspace. Called
        #   lazily, only when a session actually boots.
        # @param cwd [String] invocation directory
        def initialize(config: nil, executor: nil, root_resolver: nil, nav_runner: nil,
          workspace: nil, workspace_factory: nil, cwd: Dir.pwd, env: ENV, scope: nil, project_runner: nil,
          eyes_evidence: nil)
          @config = config || Ace::Overseer.config
          @executor = executor || Ace::Herdr::Molecules::HerdrExecutor.new
          @control_surface = Ace::Herdr::Organisms::ControlSurface.new(executor: @executor)
          @root_resolver = root_resolver || Molecules::ProjectRootResolver.new
          @nav_runner = nav_runner || method(:run_nav)
          @workspace = workspace
          @workspace_factory = workspace_factory
          @cwd = cwd
          @env = env
          @scope = scope
          @project_runner = project_runner || Molecules::ProjectBundle.new
          @eyes_evidence = eyes_evidence || Molecules::EyesReadiness.new(env: env)
        end

        # @param dry_run [Boolean] report the plan without creating a
        #   session, syncing, or invoking any model
        # @return [Hash] {status: started|reused|blocked|dry_run, scope,
        #   root, label, workspace, pane, agent, profile, instructions,
        #   replaced_pane, message}; scope lab additionally carries
        #   {projects: [{id, path, status, ...}], project_count, ready}
        def call(dry_run: false)
          plan = Atoms::StartContract.normalize(Atoms::StartContract.bootstrap(@config, scope: @scope || "lab"))
          if @scope && plan["scope"] != @scope
            raise Ace::Overseer::Error, "configured start scope '#{plan["scope"]}' conflicts with requested '#{@scope}'; nested lab scopes are refused"
          end
          return lab_start(plan, dry_run) if plan["scope"] == "lab"

          root = @root_resolver.resolve(cwd: @cwd)
          label = Atoms::StartContract.session_label(root)
          instructions_path = resolve_instructions(plan["instructions"], root)

          report = base_report(plan, root, label, instructions_path)
          if dry_run
            return report.merge("status" => "dry_run",
              "message" => "dry-run: session would start with this plan; nothing was created")
          end

          prepare_eyes(root, plan)
          owner = owner_pane(label)
          if owner
            conflict = owner_conflict(owner, root)
            if conflict
              return report.merge("status" => "blocked", "pane" => owner["id"], "message" => conflict)
            end

            state = agent_state(owner["id"])
            if state
              # A live process does not prove that its first prompt was
              # delivered. Never repeat an uncertain submission on reuse.
              Molecules::SessionEnvironment.new(env: @env).verify_manager!(@executor, owner["id"], root, "project-overseer") if @env["ACE_TOOLCHAIN"] == "installed"
              warning = reused_session_warning(state, pane: owner["id"], root: root)
              return report.merge("status" => "reused", "pane" => owner["id"],
                "workspace" => owner["workspace_id"] || owner["workspace"],
                "prompt_failed" => !warning.nil?,
                "message" => warning ||
                  "existing project overseer session reused; no second session created")
            end
            # a dead owner is replaced after observing the real state —
            # the new identity is reported, the old pane is left to the
            # operator's pane hygiene
            report["replaced_pane"] = owner["id"]
          end

          # resolved only once a session actually boots, so a merely
          # reused lab project never creates an empty space
          workspace = boot_workspace(label)
          report["workspace"] = workspace

          pane = boot_session(workspace, label, root, plan, instructions_path)
          prompt_warning = first_prompt(pane, root)
          report.merge("status" => "started", "pane" => pane,
            "prompt_failed" => !prompt_warning.nil?,
            "message" => prompt_warning ||
              "project overseer session started; the agent reads its " \
              "private tasks and project state and stays idle when there is no work")
        rescue Ace::Overseer::Error => e
          blocked(e.message)
        rescue Ace::Herdr::ExecutorError => e
          # herdr failures (pane list, agent probe, session boot) surface
          # as a blocked start report naming herdr — never an unhandled
          # exception out of `ace-overseer start`
          blocked("herdr failed while preparing the overseer session: #{e.message}")
        end

        # Bare start is just the foreground harness entrypoint. It does
        # not discover a terminal, inspect agents or analyze topology.
        def bootstrap(dry_run: false)
          plan = Atoms::StartContract.normalize(@config)
          unless plan["profile"]["harness"] == "pi"
            raise Ace::Overseer::Error, "foreground start requires the configured pi harness"
          end
          raise Errno::ENOENT, @cwd unless File.directory?(@cwd)
          root = File.realpath(@cwd)
          # A new lab may not yet be a repository; an existing project/worktree
          # must resolve through Git to its canonical owner.
          if Pathname.new(root).ascend.any? { |directory| directory.join(".git").exist? }
            root = @root_resolver.resolve(cwd: root)
          end
          source = plan["instructions"]
          guide = if %w[wfi://overseer/lab-start wfi://overseer/start].include?(source)
            filename = source.end_with?("lab-start") ? "lab-start.wf.md" : "start.wf.md"
            File.join(Ace::Overseer.gem_root, "handbook/workflow-instructions/overseer", filename)
          else
            resolve_instructions(source, root)
          end
          raise Ace::Overseer::Error, "standing instructions file is missing: #{guide}" unless File.file?(guide)
          command = ["pi", "--model", plan["profile"]["model"]]
          command += Ace::Herdr::Molecules::InstalledPiExtensions.arguments
          thinking = plan["profile"]["thinking"]
          command += ["--thinking", thinking] if thinking
          command += ["--append-system-prompt", guide, Atoms::StartContract::FIRST_TURN_PROMPT]
          eyes_path = dry_run ? nil : prepare_eyes(root, plan)
          {"eyes_config" => eyes_path, "status" => dry_run ? "dry_run" : "foreground", "scope" => plan["scope"],
            "root" => root, "profile" => plan["profile_name"],
            "instructions" => {"source" => source, "path" => guide},
            "command" => command, "message" => "launch the coordinator in the current terminal"}
        rescue Ace::Herdr::ExecutorError => e
          blocked(e.message)
        rescue SystemCallError => e
          blocked("foreground start cannot access its working directory: #{e.class}")
        end

        # Explicit tool available to the running Lab agent. This operation
        # manages configured project children, never the coordinator itself.
        def reconcile(dry_run: false)
          plan = Atoms::StartContract.normalize(@config)
          raise Ace::Overseer::Error, "project reconciliation requires lab scope" unless plan["scope"] == "lab"

          lab_start(plan, dry_run, reconcile: true)
        end

        private

        # --- lab scope (task 8xs.t.pu0.a) -----------------------------------
        # The lab root is its own coordination directory with its own
        # _overseer. The project list and canonical locations come from
        # the existing ace-lab topology configuration (topology.projects
        # id/path) — never from the sanitized public projection and
        # never derived from an id/label/repo name. The lab space hosts
        # ONLY the lab overseer session; EACH project boots in its OWN
        # herdr space (created/reused by its topology id),
        # so project sessions are isolated from each other and from the
        # lab overseer. Each project starts through the SAME operation
        # as a standalone start (its own cascade, its own session
        # identity); an unhealthy project is reported per-project while
        # healthy projects continue; a repeated start repairs only what
        # is missing and never restarts healthy sessions or closes
        # manual panes.
        def lab_start(plan, dry_run, reconcile: false)
          lab_root = File.realpath(@cwd)
          base = {"status" => nil, "scope" => "lab", "root" => lab_root,
                  "label" => Atoms::StartContract.session_label(lab_root),
                  "workspace" => nil, "pane" => nil, "agent" => AGENT_NAME,
                  "profile" => plan["profile_name"],
                  "instructions" => {"source" => plan["instructions"], "path" => nil},
                  "replaced_pane" => nil, "projects" => [], "project_count" => 0,
                  "ready" => nil, "message" => nil}
          base["instructions"]["path"] = resolve_instructions(plan["instructions"], lab_root) unless reconcile

          projects = begin
            Ace::Lab::Molecules::ProjectLocations.read(lab_root)
          rescue Ace::Lab::InvalidConfigurationError => e
            return base.merge("status" => "blocked",
              "message" => "lab topology could not be read: #{e.message}")
          end

          if projects.any? { |project|
            project["path"].to_s.empty? == false &&
                File.directory?(project["path"]) && File.realpath(project["path"]) == lab_root
          }
            return base.merge("status" => "blocked",
              "message" => "the lab root '#{lab_root}' is itself declared as a project; " \
                "conflicting lab/project roles are refused")
          end

          if dry_run
            return base.merge("status" => "dry_run", "project_count" => projects.size,
              "projects" => projects.map { |project|
                {"id" => project["id"], "path" => project["path"],
                 "status" => "would_start"}
              },
              "message" => "dry-run: the lab space with the lab overseer session and " \
                "#{projects.size} project space(s)/overseer(s) would start; nothing was created")
          end

          if reconcile
            base["coordinator_managed"] = false
            session = {}
            lab_ready = true
          else
            workspace = lab_workspace
            base["workspace"] = workspace

            # The lab's OWN overseer session (the wfi://overseer/lab-start
            # guide assumes it): booted or reused in the lab space before
            # any project, so the lab-start instructions reach an agent.
            session = boot_lab_session(workspace, plan, base["instructions"]["path"], lab_root)
            if session["status"] == "blocked"
              return base.merge("status" => "blocked", "pane" => session["pane"],
                "message" => session["message"])
            end

            base["pane"] = session["pane"]
            base["replaced_pane"] = session["replaced_pane"]
            base["prompt_failed"] = !session["prompt_failed"].nil? && session["prompt_failed"]

            # Readiness REQUIRES a confirmed first turn (review R7): a
            # started/reused session whose first-turn delivery failed or
            # stays unconfirmed is NOT ready, whatever its process state.
            lab_ready = !session["prompt_failed"]
          end

          # An empty configured list is a valid idle lab: the lab
          # overseer itself still runs (and must be initialized).
          if projects.empty?
            message = reconcile ? "no project children configured" : "no projects configured"
            message += "; #{session["message"]}" if session["message"]
            return base.merge("status" => lab_ready ? "ready" : "partial",
              "ready" => lab_ready, "project_count" => 0, "message" => message)
          end

          results = projects.map { |project| start_project(project, lab_root) }
          healthy = ->(result) { %w[started reused].include?(result["status"]) && !result["prompt_failed"] }
          ready = lab_ready && results.all?(&healthy)
          summary = "#{results.count(&healthy)}/#{results.size} project overseers ready"
          summary += "; lab overseer: #{session["message"]}" if session["message"]
          base.merge("status" => ready ? "ready" : "partial", "ready" => ready,
            "projects" => results, "project_count" => results.size,
            "message" => summary)
        rescue Ace::Overseer::Error, Ace::Herdr::ExecutorError, SystemCallError => e
          # A lab-level failure keeps the lab context (scope/root/label)
          # so callers can tell it from a per-project blocked result.
          base ||= blocked(nil).merge("scope" => "lab", "projects" => [], "project_count" => 0, "ready" => false)
          base.merge("status" => "blocked", "message" => "lab start failed: #{e.message}")
        end

        # The lab's own herdr space, created once and reused by title.
        # The title is namespaced (see LAB_SPACE_TITLE) so it can never
        # collide with a session/space title derived from a project
        # directory name (e.g. a project rooted at a directory literally
        # named "lab" owns "overseer-lab").
        def lab_workspace
          find_or_create_workspace(LAB_SPACE_TITLE)
        end

        # A herdr space by title, created when absent: the lab space
        # ("overseer-lab") and each project's OWN space (titled by the
        # project's session label, so a repeated lab start converges on
        # the same space). herdr spaces are flat (tmux-session
        # analogue, no parent/child nesting) — the lab context owns
        # them by creating/reusing them from this one start flow.
        def find_or_create_workspace(title)
          found = find_workspace(title)
          return found if found

          created = @executor.workspace_create(label: title).parsed_json
          dig_workspace(created)
        rescue Ace::Herdr::ExecutorUnavailableError => e
          raise Ace::Overseer::Error, "herdr is unavailable: #{e.message}"
        end

        # An existing herdr space by title, or nil — never creates. A
        # titled entry without an id is REUSED (its title is the
        # workspace reference), never treated as absent: creating a
        # second space with the same title would duplicate the space.
        def find_workspace(title)
          found = @control_surface.list_workspaces.find { |entry| entry[:title] == title }
          return nil unless found

          found[:id] || found[:title]
        rescue Ace::Herdr::ExecutorUnavailableError => e
          raise Ace::Overseer::Error, "herdr is unavailable: #{e.message}"
        end

        # The lab's own session through the SAME identity rules as a
        # project session (label from the lab root, cwd at the lab
        # root, live owner reused, dead owner replaced). The lab root
        # is a coordination directory, not a repository, so a live
        # owner is matched by its cwd directly — never through
        # project-root resolution.
        def boot_lab_session(workspace, plan, instructions_path, lab_root)
          prepare_eyes(lab_root, plan)
          label = Atoms::StartContract.session_label(lab_root)
          owner = owner_pane(label)
          replaced = nil
          if owner
            owner_cwd = owner["cwd"].to_s
            matching = !owner_cwd.empty? &&
              begin
                File.realpath(owner_cwd) == lab_root
              rescue
                false
              end
            unless matching
              return {"status" => "blocked", "pane" => nil, "replaced_pane" => nil,
                      "message" => "owner pane '#{owner["id"]}' works in '#{owner_cwd}', which is " \
                  "not the lab root '#{lab_root}'; refusing to take over a foreign session"}
            end
            state = agent_state(owner["id"])
            if state
              Molecules::SessionEnvironment.new(env: @env).verify_manager!(@executor, owner["id"], lab_root, "lab-overseer") if @env["ACE_TOOLCHAIN"] == "installed"
              warning = reused_session_warning(state, pane: owner["id"], root: lab_root)
              return {"status" => "reused", "pane" => owner["id"], "replaced_pane" => nil,
                      "prompt_failed" => !warning.nil?, "message" => warning}
            end

            replaced = owner["id"]
          end

          pane = boot_session(workspace, label, lab_root, plan, instructions_path)
          prompt_warning = first_prompt(pane, lab_root)
          {"status" => "started", "pane" => pane, "replaced_pane" => replaced,
           "prompt_failed" => !prompt_warning.nil?, "message" => prompt_warning}
        rescue Ace::Overseer::Error => e
          {"status" => "blocked", "pane" => nil, "replaced_pane" => nil, "message" => e.message}
        end

        # One project through the SAME operation as a standalone start:
        # its own cascade (config_at), its own canonical root and session
        # identity. A missing path or unreadable directory is THAT
        # project's failure — the others continue.
        def start_project(project, lab_root)
          id = project["id"]
          path = project["path"]
          if path.nil? || path.to_s.strip.empty?
            return {"id" => id, "path" => nil, "status" => "blocked",
                    "message" => "project '#{id}' declares no path in the lab topology"}
          end
          unless File.directory?(path)
            return {"id" => id, "path" => path, "status" => "blocked",
                    "message" => "project '#{id}' directory '#{path}' does not exist"}
          end

          if id == LAB_SPACE_TITLE
            return {"id" => id, "path" => path, "status" => "blocked",
                    "message" => "project id '#{id}' is reserved for the lab workspace"}
          end
          root = @root_resolver.resolve(cwd: path)
          label = Atoms::StartContract.session_label(root)
          owner = owner_pane(label)
          workspace = if owner && agent_state(owner["id"])
            reference = owner["workspace"] || owner["workspace_id"]
            if reference.to_s.strip.empty?
              raise Ace::Overseer::Error,
                "live project owner '#{owner["id"]}' reports no workspace; " \
                "refusing ambient fallback or a separate project workspace"
            end
            reference
          else
            find_or_create_workspace(id)
          end
          report = @project_runner.call(root: root, workspace: workspace, env: @env)

          report.merge("id" => id, "path" => path)
        rescue Ace::Overseer::Error, Ace::Herdr::ExecutorError => e
          {"id" => id, "path" => path, "status" => "blocked", "message" => e.message}
        end

        def base_report(plan, root, label, instructions_path)
          {"status" => nil, "scope" => plan["scope"], "root" => root, "label" => label,
           "workspace" => nil, "pane" => nil, "agent" => AGENT_NAME,
           "profile" => plan["profile_name"], "instructions" =>
             {"source" => plan["instructions"], "path" => instructions_path},
           "replaced_pane" => nil, "prompt_failed" => false, "message" => nil}
        end

        def blocked(message)
          {"status" => "blocked", "scope" => nil, "root" => nil, "label" => nil,
           "workspace" => nil, "pane" => nil, "agent" => AGENT_NAME, "profile" => nil,
           "instructions" => nil, "replaced_pane" => nil, "prompt_failed" => false,
           "message" => message}
        end

        # wfi:// (and sibling protocol) sources resolve through the
        # project's own ace-nav; an absolute path is used verbatim. The
        # resolved file is the harness's standing-instruction source.
        # The executable comes from the repo toolchain policy
        # (Ace::Support::Cli::Toolchain): auto mode prefers the
        # project's bin/ binstub and falls back to PATH; installed mode
        # (ACE_TOOLCHAIN=installed) ALWAYS uses the installed gem
        # launcher — a checkout inside the project is data, never the
        # runtime source.
        def resolve_instructions(source, root)
          return source unless source.include?("://")

          binary = begin
            Ace::Support::Cli::Toolchain.executable("ace-nav", project_root: root,
              prefer_project: !Process.uid.zero?)
          rescue Ace::Support::Cli::Toolchain::Error => e
            raise Ace::Overseer::Error,
              "cannot resolve the ace-nav executable for the start instructions: #{e.message}"
          end
          result = @nav_runner.call([binary, "resolve", source], root)
          path = (result["status"] == "ok") ? result["out"].to_s.lines.first.to_s.strip : nil
          if path.nil? || path.empty?
            raise Ace::Overseer::Error,
              "start instructions '#{source}' do not resolve through ace-nav " \
                "for project '#{File.basename(root)}'"
          end

          path
        end

        # The herdr space a NEW session boots in: the explicit id seam,
        # the lab-managed factory (each project's OWN space, titled by
        # its session label), or the caller's ambient resolution.
        def boot_workspace(label)
          return @workspace if @workspace
          return @workspace_factory.call(label) if @workspace_factory

          resolve_workspace
        end

        # Same workspace policy as ControlSurface: the caller's herdr
        # workspace when invoked from a pane, otherwise the current
        # pane projection; an environment without herdr is a blocked
        # start, never a guessed session.
        def resolve_workspace
          env = ENV["HERDR_WORKSPACE_ID"].to_s
          return env unless env.empty?

          json = @executor.pane_current.parsed_json
          workspace = dig_workspace(json)
          unless workspace
            raise Ace::Overseer::Error,
              "cannot resolve the herdr workspace; run ace-overseer start " \
                "inside a herdr pane or start herdr first"
          end

          workspace
        rescue Ace::Herdr::ExecutorUnavailableError => e
          raise Ace::Overseer::Error, "herdr is unavailable: #{e.message}"
        end

        # The live pane owning this project's overseer label.
        def owner_pane(label)
          # boot_session names the TAB, not the terminal title. Pi and shell
          # applications may change terminal titles at any time.
          tabs = @control_surface.list_tabs.select { |entry| entry[:title] == label }
          return nil if tabs.empty?

          panes = @control_surface.list_panes
          owners = tabs.map do |tab|
            matches = panes.select { |pane| pane[:tab] == tab[:id] }
            if tab[:id].to_s.empty? || matches.length != 1 || matches.first[:id].to_s.empty?
              raise Ace::Overseer::Error,
                "overseer tab '#{label}' has no unique owner pane; refusing an ambiguous session"
            end
            matches.first
          end
          if owners.length > 1
            # A replaced dead owner may retain its tab. Only a single live
            # agent identifies an unambiguous current owner. When all agents
            # exited, keep their panels for diagnostics and create a fresh one;
            # there is no live owner to choose or take over.
            live = owners.select { |pane| !agent_state(pane[:id]).nil? }
            return nil if live.empty?
            if live.length > 1
              raise Ace::Overseer::Error,
                "multiple overseer tabs '#{label}' have no unique live owner; refusing an ambiguous session"
            end
            owners = live
          end
          owners.first.transform_keys(&:to_s)
        rescue Ace::Herdr::ExecutorUnavailableError => e
          raise Ace::Overseer::Error, "herdr is unavailable: #{e.message}"
        end

        # A live owner whose cwd belongs to a DIFFERENT canonical root
        # is a conflict — it is never silently taken over. Returns the
        # conflict message or nil when the owner matches the root.
        def owner_conflict(owner, root)
          owner_cwd = owner["cwd"].to_s
          if owner_cwd.empty?
            return "owner pane '#{owner["id"]}' reports no working directory; " \
              "verify the session manually before starting"
          end

          owner_root = @root_resolver.resolve(cwd: owner_cwd)
          if owner_root != root
            return "owner pane '#{owner["id"]}' works in '#{owner_cwd}', which " \
              "resolves to '#{owner_root}', not the project root '#{root}'; " \
                "refusing to take over a foreign session"
          end

          nil
        rescue Ace::Overseer::Error
          "owner pane '#{owner["id"]}' works in '#{owner_cwd}', which does not " \
            "resolve to the project root '#{root}'; refusing to take over a " \
              "foreign session"
        end

        # Live agent classification from the existing herdr session
        # state: returns the agent_status string ("idle", "working",
        # "blocked", "done", "unknown", or "" when the payload carries
        # no recognizable status), or nil when NO agent lives in the
        # pane (AgentNotFoundError). This is the "live process" half of
        # the live-vs-completed-start distinction; delivery
        # confirmation comes from first_prompt's activity gate.
        def agent_state(pane)
          json = @executor.agent_get(pane).parsed_json
          raise Ace::Overseer::Error, "herdr returned a malformed agent response; preserve the existing session" unless json.is_a?(Hash)

          agent = json["agent"]
          agent = json["result"]["agent"] if agent.nil? && json["result"].is_a?(Hash)
          agent = json["result"] if agent.nil? && json["result"].is_a?(Hash)
          raise Ace::Overseer::Error, "herdr returned no agent identity; preserve the existing session" unless agent.is_a?(Hash)

          if @env["ACE_TOOLCHAIN"] == "installed" && !agent["agent"] && !agent["agent_session"]
            return nil if exited_manager?(pane, agent)
            raise Ace::Overseer::Error, "manager exit is unconfirmed; preserve the owner pane"
          end
          agent["agent_status"].to_s
        rescue Ace::Herdr::AgentNotFoundError
          nil
        end

        # Herdr preserves the name on a shell after Pi exits. Never
        # relaunch on an unknown session or a pending native request.
        def exited_manager?(pane, agent)
          return false unless agent["pane_id"] == pane && agent["terminal_id"] && !agent["launch_pending"] &&
            agent["name"].to_s.match?(/\Aace-overseer-[0-9a-f]{12}(?:-[0-9a-f]{6})?\z/)
          info = @executor.pane_process_info(pane).parsed_json.dig("result", "process_info")
          shell = info && info["shell_pid"]
          shell.is_a?(Integer) && shell.positive? && info["pane_id"] == pane &&
            info["foreground_process_group_id"] == shell && info["guarded_prompt"] == true &&
            info["guarded_input_drain"] == true && info.dig("guarded_prompt_origin", "terminal_id") == agent["terminal_id"] &&
            info["foreground_processes"].is_a?(Array) && info["foreground_processes"].size == 1 &&
            info.dig("foreground_processes", 0, "pid") == shell
        end

        # Boots the session: one herdr tab labeled with the owner
        # identity, cwd at the project root, then the harness agent with
        # the configured profile and the packaged guide as standing
        # instructions (passthrough args). Ends at the started agent —
        # the first prompt is a SEPARATE step (first_prompt) so a
        # delivery failure never reports a live agent as not started.
        def boot_session(workspace, label, root, plan, instructions_path)
          tab = @executor.tab_create(workspace_id: workspace, label: label, cwd: root)
            .parsed_json
          pane = dig_pane(tab)
          unless pane
            raise Ace::Overseer::Error,
              "herdr created tab '#{label}' but reported no root pane"
          end

          args = ["--model", plan["profile"]["model"]]
          if plan["profile"]["thinking"]
            args += ["--thinking", plan["profile"]["thinking"]]
          end
          args += ["--append-system-prompt", instructions_path]

          if @env["ACE_TOOLCHAIN"] == "installed"
            role = plan["scope"] == "lab" ? "lab-overseer" : "project-overseer"
            start_installed_agent(pane, root, role, plan, args)
          else
            Molecules::ProjectBundle.with_shell_setup(root, env: @env) do |command, marker|
              @executor.pane_run(pane, command)
              @executor.pane_wait_output(pane, pattern: marker, timeout_ms: START_TIMEOUT_MS)
            end
            Molecules::SessionEnvironment.new(env: @env).with_environment(root: root, role: "project-overseer",
              eyes_config: prepare_eyes(root, plan)) do |file, _directory, _profile|
              @executor.agent_start(name: "#{AGENT_NAME}-#{Digest::SHA256.hexdigest(root)[0, 12]}", kind: plan["profile"]["harness"],
                pane: pane, timeout_ms: START_TIMEOUT_MS, args: args, env_file: file)
            end
          end
          pane
        rescue Ace::Herdr::WaitTimeoutError => e
          raise Ace::Overseer::Error, "runtime setup was not confirmed; agent not started: #{e.message}"
        rescue Ace::Herdr::CommandError => e
          raise Ace::Overseer::Error, "herdr failed to start the overseer session: #{e.message}"
        end

        # A failed native start can still have created a process. Close the
        # pane before deleting its credentials; if closure is unconfirmed,
        # preserve the directory and report that recovery is required.
        def prepare_eyes(root, plan)
          Molecules::EyesConfiguration.prepare(root: root,
            recipient: @config["owner"] || (plan["scope"] == "lab" ? "lab-overseer" : "overseer"))
        end

        def start_installed_agent(pane, root, role, plan, args)
          credentials = nil
          raise Ace::Overseer::Error, "installed manager requires Pi" unless plan.dig("profile", "harness") == "pi"
          environment = Molecules::SessionEnvironment.new(env: @env)
          environment.with_environment(root: root, role: role, eyes_config: prepare_eyes(root, plan)) do |file, directory, _profile|
            credentials = directory
            name = "#{AGENT_NAME}-#{Digest::SHA256.hexdigest(root)[0, 12]}-#{SecureRandom.hex(3)}"
            @executor.agent_start(name: name, kind: plan["profile"]["harness"],
              pane: pane, timeout_ms: START_TIMEOUT_MS, args: args, env_file: file)
            environment.verify_manager!(@executor, pane, root, role)
          end
        rescue StandardError, Interrupt
          begin
            @executor.pane_close(pane)
          rescue Ace::Herdr::PaneNotFoundError
            # Native owner confirms there is no surviving pane.
          rescue Ace::Herdr::ExecutorError => cleanup_error
            raise Ace::Overseer::Error, "coordinator start failed and pane cleanup is unconfirmed; preserve its credentials and inspect #{pane}: #{cleanup_error.message}"
          end
          Molecules::SessionEnvironment.cleanup(credentials)
          raise
        end

        # `agent start` success only means the interactive agent is
        # ready for input; the first prompt begins the session's first
        # turn (state read, /eyes arming). Delivery is CONFIRMED through
        # herdr's activity gate (`agent prompt --wait`) observes activity;
        # it does not prove that this exact prompt was consumed or that eyes
        # are armed. A stall, timeout or pre-send failure is an uncertain
        # outcome, returned as a visible warning instead of a readiness
        # claim. The process exists, but may already have begun its turn.
        def first_prompt(pane, root)
          response = @executor.agent_prompt(pane: pane, text: Atoms::StartContract::FIRST_TURN_PROMPT,
            wait: true, until_states: %w[working blocked], timeout_ms: FIRST_TURN_TIMEOUT_MS)
          observed = response.parsed_json
          result = observed.is_a?(Hash) ? observed["result"] : nil
          agent = result.is_a?(Hash) && result["type"] == "agent_prompted" ? result["agent"] : nil
          activity = agent.is_a?(Hash) ? agent["agent_status"] : nil
          unless activity == "working"
            detail = activity == "blocked" ? " (blocked)" : ""
            return "the first prompt did not confirm working activity#{detail}; " \
              "inspect the existing session before taking further action"
          end
          state = agent_state(pane)
          unless %w[working idle done].include?(state)
            description = state.nil? ? "unavailable" : (state.empty? ? "unknown" : state)
            return "the agent is #{description}; its first turn or readiness " \
              "cannot be confirmed — inspect the existing session before taking further action"
          end
          observation_warning(pane, root)
        rescue Ace::Herdr::ExecutorError, Ace::Overseer::Error => e
          "the agent is started, but its first turn could not be " \
            "confirmed delivered (#{e.message}); inspect the existing session " \
              "and resolve the uncertain delivery before taking further action"
        end

        # A REUSED live agent proves a process, not a completed start.
        # No process state distinguishes the original prompt from later
        # activity, or proves that the standing observer is armed.
        # Report uncertainty and preserve the session rather than resend.
        def reused_session_warning(state, pane:, root:)
          case state
          when "working", "idle", "done"
            observation_warning(pane, root)
          when "blocked"
            "the reused agent is blocked and cannot be considered ready — inspect its pending decision or error"
          else
            "the reused agent state is '#{state}'; its first turn could not " \
              "be verified — inspect the session before relying on it"
          end
        end

        def observation_warning(pane, root)
          required = Atoms::ObservationSources::REQUIRED.dup
          required << Atoms::ObservationSources::PROJECT_SESSIONS if File.file?(File.join(root, ".ace/lab/config.yml"))
          return nil if @eyes_evidence.ready?(pane: pane, root: root, prompt: Atoms::StartContract::FIRST_TURN_PROMPT, required_sources: required)

          "first turn and live eyes observation are not yet verified; required sources: #{required.join(", ")}; " \
            "preserve the session and recheck after its state changes"
        end

        def dig_pane(json)
          return nil unless json.is_a?(Hash)

          result = json["result"]
          if result.is_a?(Hash)
            root = result["root_pane"]
            return root["pane_id"] || root["id"] if root.is_a?(Hash)
          end
          json["pane_id"] || json["pane"] || json["id"]
        end

        # Exactly the canonical workspace keys ace-herdr itself digs
        # (workspace_id/workspaceId, as in HerdrExecutor consumers like
        # Dispatcher/ControlSurface) — no broader key guessing.
        def dig_workspace(json)
          result = json.is_a?(Hash) ? json["result"] : nil
          source = result.is_a?(Hash) ? result : json
          return nil unless source.is_a?(Hash)

          workspace = source["workspace"]
          return workspace["workspace_id"] if workspace.is_a?(Hash)

          source["workspace_id"] || source["workspaceId"]
        end

        def run_nav(argv, cwd)
          out, err, status = Open3.capture3(*argv, chdir: cwd)
          {"status" => status.success? ? "ok" : (status.exitstatus || "signal"),
           "out" => out, "err" => err}
        rescue Errno::ENOENT
          {"status" => "enoent", "out" => "", "err" => ""}
        rescue SystemCallError, IOError => e
          {"status" => "exec_failed", "out" => "", "err" => e.class.name}
        end
      end
    end
  end
end
