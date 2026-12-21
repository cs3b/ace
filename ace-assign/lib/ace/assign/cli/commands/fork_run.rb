# frozen_string_literal: true

require "fileutils"
require "yaml"
require_relative "../../molecules/fork_policy"

module Ace
  module Assign
    module CLI
      module Commands
        # Prepare and validate a subtree-scoped fork execution session.
        class ForkRun < Ace::Support::Cli::Command
          include Ace::Support::Cli::Base
          include AssignmentTarget

          STALL_REASON_MAX = 2000

          desc "Prepare fork execution for an entire subtree"

          option :root, desc: "Fork subtree root step number (e.g., 010.01)"
          option :assignment, desc: "Target specific assignment ID"
          option :provider, desc: "LLM provider:model override (e.g., codex:gpt-5, claude:sonnet)"
          option :cli_args, desc: "Extra CLI args for provider process"
          option :timeout, type: :integer, desc: "Execution timeout in seconds"
          option :launch_mode, desc: "Launch mode: auto, headless, tmux, or herdr"
          option :callback, type: :boolean, default: false, desc: "Capture the origin pane and let the forked agent send a final callback message there"
          option :quiet, aliases: ["-q"], type: :boolean, default: false, desc: "Suppress non-essential output"
          option :debug, aliases: ["-d"], type: :boolean, default: false, desc: "Show debug output"

          def initialize(launcher: nil)
            super()
            @launcher = launcher || Molecules::ForkSessionLauncher.new
          end

          def call(**options)
            target = resolve_assignment_target(options)
            executor = build_executor_for_target(target)
            result = executor.status
            assignment = result[:assignment]
            state = result[:state]
            current = result[:current]

            root_step = resolve_root_step(state, current, options[:root], target.scope)
            state.check_recovery!
            ensure_root_is_fork!(root_step)
            resolved_provider = resolved_provider_for(root_step, options[:provider])
            resolved_launch_mode = resolved_launch_mode_for(root_step, options[:launch_mode])
            callback_pane = resolve_callback_pane(options[:callback], resolved_launch_mode)

            if state.subtree_complete?(root_step.number)
              check_failures!(state, root_step.number)
              puts "Subtree #{root_step.number} is already complete." unless options[:quiet]
              return
            end

            ensure_not_same_scoped_refork!(assignment_id: assignment.id, fork_root: root_step.number)

            # The project model policy refuses before any session starts and
            # before the subtree is marked active: no non-policy provider, and
            # no planner subtree under inline planning.
            Molecules::ForkPolicy.refuse_non_policy_provider!(resolved_provider, cli_args: options[:cli_args])
            Molecules::ForkPolicy.refuse_planner_subtree!(state.subtree_steps(root_step.number), root_step.number)

            unless options[:quiet]
              next_step = state.next_workable_in_subtree(root_step.number)
              puts "Starting fork subtree execution: #{root_step.number} - #{root_step.name}"
              puts "Assignment: #{assignment.id}"
              puts "Provider: #{resolved_provider}"
              puts "Launch mode: #{resolved_launch_mode}"
              puts "Callback pane: #{callback_pane}" if callback_pane
              puts "Timeout: #{options[:timeout] || Ace::Assign.config.dig("execution", "timeout") || Molecules::ForkSessionLauncher::DEFAULT_TIMEOUT}s"
              puts "Next step: #{next_step.number} - #{next_step.name}" if next_step
            end

            if state.active_branch_conflict_in_subtree?(root_step.number)
              active_refs = state.active_in_subtree(root_step.number).map { |step| "#{step.number}(#{step.name})" }.join(", ")
              raise StepErrors::InvalidState, "Cannot fork-run subtree #{root_step.number}: multiple active branches already exist (#{active_refs})."
            end

            if root_step.status == :pending
              step_writer = Molecules::StepWriter.new
              step_writer.mark_active(root_step.file_path)
            end

            launch_result = launcher.launch(
              assignment_id: assignment.id,
              fork_root: root_step.number,
              provider: resolved_provider,
              cli_args: options[:cli_args],
              timeout: options[:timeout],
              cache_dir: assignment.cache_dir,
              launch_mode: resolved_launch_mode,
              callback_pane: callback_pane
            )
            record_fork_pid_info(root_step, launch_result)

            if callback_pane
              puts "Fork subtree #{root_step.number} launched in callback mode." unless options[:quiet]
              return
            end

            refreshed = executor.status
            refreshed_state = refreshed[:state]

            refreshed_state.check_recovery!
            check_failures!(refreshed_state, root_step.number)

            unless refreshed_state.subtree_complete?(root_step.number)
              active = refreshed_state.current_in_subtree(root_step.number) || refreshed_state.current
              active_msg = active ? " Current step: #{active.number} (#{active.name})." : ""
              last_msg = read_last_message(assignment.cache_dir, root_step.number)
              stall_reason = build_stall_reason(last_msg)
              session_meta = read_session_metadata(assignment.cache_dir, root_step.number)

              if stall_reason && active
                step_writer = Molecules::StepWriter.new
                step_writer.update_frontmatter(active.file_path, {"stall_reason" => stall_reason})
              end

              session_info = session_meta&.dig("session_id") ? " Session: #{session_meta["session_id"]}" : ""
              error_msg = "Fork subtree #{root_step.number} did not complete within spawned session.#{active_msg}#{session_info}"
              error_msg += "\n\nAgent's last message:\n#{stall_reason}" if stall_reason
              raise Error, error_msg
            end

            # Clear any stale stall_reason left by a previous failed attempt.
            stale_steps = refreshed_state.subtree_steps(root_step.number).select(&:stall_reason)
            if stale_steps.any?
              step_writer = Molecules::StepWriter.new
              stale_steps.each do |step|
                step_writer.update_frontmatter(step.file_path, {"stall_reason" => nil})
              end
            end

            puts "Fork subtree #{root_step.number} completed successfully." unless options[:quiet]
          end

          private

          attr_reader :launcher

          def check_failures!(state, root)
            return unless state.subtree_failed?(root)

            failed = state.unresolved_failures.select { |step| state.in_subtree?(root, step.number) }
            refs = failed.map { |step| "#{step.number}(#{step.name})" }.join(", ")
            raise Error, "Fork subtree #{root} failed: #{refs}"
          end

          def read_session_metadata(cache_dir, fork_root)
            return nil unless cache_dir

            meta_file = File.join(cache_dir, "sessions", "#{fork_root}-session.yml")
            return nil unless File.exist?(meta_file)

            YAML.safe_load_file(meta_file)
          rescue SystemCallError, Psych::SyntaxError
            nil
          end

          def read_last_message(cache_dir, fork_root)
            return nil unless cache_dir

            last_msg_file = File.join(cache_dir, "sessions", "#{fork_root}-last-message.md")
            return nil unless File.exist?(last_msg_file)

            content = File.read(last_msg_file).strip
            content.empty? ? nil : content
          rescue SystemCallError
            nil
          end

          def build_stall_reason(last_msg)
            return nil unless last_msg

            if last_msg.length > STALL_REASON_MAX
              last_msg[0, STALL_REASON_MAX] + "... (truncated)"
            else
              last_msg
            end
          end

          def resolve_root_step(state, current, explicit_root, scoped_root)
            if explicit_root && scoped_root && explicit_root.strip != scoped_root.strip
              raise Error, "Conflicting subtree roots: --root #{explicit_root.strip} and scope #{scoped_root.strip}"
            end

            root_ref = explicit_root&.strip
            root_ref = scoped_root&.strip if root_ref.nil? || root_ref.empty?

            if root_ref && !root_ref.empty?
              root = state.find_by_number(root_ref)
              raise StepErrors::NotFound, "Step #{root_ref} not found in queue" unless root

              return root
            end

            # Fallback for legacy behavior when no root is explicitly scoped.
            raise Error, "No active step. Use --root <step-number> or --assignment <id>@<step-number>." unless current

            root = state.nearest_fork_ancestor(current.number)
            raise Error, "Active step is not in a forked subtree. Provide --root or --assignment <id>@<step-number>." unless root

            root
          end

          def ensure_root_is_fork!(root_step)
            return if root_step.fork?

            raise Error, "Step #{root_step.number} is not fork-enabled (context: fork missing)."
          end

          def resolved_provider_for(root_step, cli_provider)
            explicit = cli_provider&.to_s&.strip
            return explicit unless explicit.nil? || explicit.empty?

            root_step.fork_provider || Ace::Assign.config.dig("execution", "provider") || Molecules::ForkSessionLauncher::DEFAULT_PROVIDER
          end

          def ensure_not_same_scoped_refork!(assignment_id:, fork_root:)
            return unless Molecules::ForkSessionLauncher.same_scoped_refork?(
              assignment_id: assignment_id,
              fork_root: fork_root
            )

            raise Error,
              "Cannot fork-run subtree #{assignment_id}@#{fork_root}: already running inside that scoped subtree. Continue inline instead of calling fork-run again."
          end

          def resolved_launch_mode_for(root_step, cli_launch_mode)
            explicit = cli_launch_mode&.to_s&.strip
            return explicit unless explicit.nil? || explicit.empty?

            root_step.fork_mode ||
              Ace::Assign.config.dig("execution", "launch_mode") ||
              Molecules::ForkSessionLauncher::DEFAULT_LAUNCH_MODE
          end

          def resolve_callback_pane(callback_enabled, launch_mode)
            return nil unless callback_enabled

            unless Molecules::ForkSessionLauncher::TERMINAL_LAUNCH_MODES.include?(launch_mode)
              raise Error, "--callback requires a terminal launch mode (tmux or herdr) so the origin pane can be addressed."
            end

            pane = launcher.respond_to?(:callback_pane) ? launcher.callback_pane(runtime: launch_mode) : nil
            pane = pane.to_s.strip
            raise Error, "--callback requires a resolvable origin pane." if pane.empty?

            pane
          end

          def record_fork_pid_info(root_step, launch_result)
            pid_info = launch_result.is_a?(Hash) ? launch_result[:fork_pid_info] : nil
            return unless pid_info

            pid_file = write_pid_file(root_step, pid_info)
            step_writer = Molecules::StepWriter.new
            step_writer.record_fork_pid_info(
              root_step.file_path,
              launch_pid: pid_info[:launch_pid] || Process.pid,
              tracked_pids: pid_info[:tracked_pids] || [],
              pid_file: pid_file
            )
          rescue
            # Keep fork-run resilient even if telemetry persistence fails.
            nil
          end

          def write_pid_file(root_step, pid_info)
            step_dir = File.dirname(root_step.file_path)
            assignment_dir = File.expand_path("..", step_dir)
            pids_dir = File.join(assignment_dir, "pids")
            FileUtils.mkdir_p(pids_dir)

            step_ref = root_step.number.to_s.gsub(/[^0-9.]/, "")
            file_name = "#{step_ref}.pid.yml"
            pid_file = File.join(pids_dir, file_name)
            payload = {
              "assignment_step" => root_step.number,
              "step_name" => root_step.name,
              "launch_pid" => (pid_info[:launch_pid] || Process.pid).to_i,
              "tracked_pids" => Array(pid_info[:tracked_pids]).map(&:to_i).uniq.sort,
              "captured_at" => Time.now.utc.iso8601
            }
            File.write(pid_file, payload.to_yaml)
            pid_file
          end
        end
      end
    end
  end
end
