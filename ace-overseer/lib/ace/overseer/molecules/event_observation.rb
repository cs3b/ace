# frozen_string_literal: true
require "ace/hitl/molecules/event_observation"
require "digest"
require_relative "project_observations"
require_relative "manager_operations"
require_relative "../atoms/observation_sources"

module Ace
  module Overseer
    module Molecules
      # Read-only standing observation (task 8xs.t.pu0.3). HITL owns
      # semantic revisions; the existing private task tree owns report
      # adoption and continuation, never this view. The projection arms
      # the started overseer with local source classes — HITL
      # events plus LocalSources (project tasks, _overseer tasks,
      # worktrees, coworker availability, assignment progress and project
      # sessions) — every
      # row read from its state owner, with per-source health so a
      # failing source degrades only itself and healthy silence projects
      # identical revisions (no model turns).
      class EventObservation
        def initialize(hitl: nil, task_manager: nil, local_sources: nil, remote_sources: nil,
          config: nil, project_observations: ProjectObservations.new)
          @hitl = hitl || Ace::Hitl::Molecules::EventObservation.new
          @tasks = task_manager || Ace::Task::Organisms::TaskManager.new
          @local_sources = local_sources || LocalSources.new(task_manager: @tasks)
          @remote_sources = remote_sources || RemoteSources.new
          @config = config || Ace::Overseer.config
          @project_observations = project_observations
        end

        def call(owner:, scope: "current", limit: 500)
          projection = nil
          hitl_error = nil
          report_roles = {}
          begin
            projection = @hitl.call(owner: owner, scope: scope, limit: limit) do |key, role|
              report_roles[key] = role
            end
          rescue StandardError => e
            hitl_error = e
          end

          private_managers = []
          local = @local_sources.call { |snapshot| private_managers = snapshot }
          remote = remote_projection
          projects = @project_observations.call(owner: owner, scope: scope, limit: limit)
          managers = begin
            @tasks.list(in_folder: "all").select { |task| !task.metadata["project_task"].to_s.empty? }
          rescue StandardError => error
            # Report adoption depends on the private owner's state. An unreadable
            # tree must leave reports pending and degrade that source, not abort
            # healthy observations or claim that a report was already accepted.
            name = Atoms::ObservationSources::OVERSEER_TASKS
            local = local.merge(
              "events" => local.fetch("events").reject { |row| row["key"] == "source:#{name}" } +
                [health_marker(name, error)],
              "sources" => local.fetch("sources").merge(name => {
                "status" => "degraded", "error" => "#{error.class}: #{error.message}"
              })
            )
            []
          end

          active = current_commissions(owner, private_managers, local)
          local.fetch("events").each do |row|
            next unless row["type"] == "overseer-task" && active[row["id"]]&.intersect?(%w[delegate handoff])
            row["commission_active"] = true
          end

          if projection.nil?
            # A degraded HITL source degrades only itself: the local
            # sources keep projecting and the failure is visible data.
            sources = local.fetch("sources").merge(remote.fetch("sources")).merge(
              Atoms::ObservationSources::HITL => {"status" => "degraded", "error" => "#{hitl_error.class}: #{hitl_error.message}"}
            )
            events = local.fetch("events") + remote.fetch("events") + healthy_markers(sources) +
              [health_marker(Atoms::ObservationSources::HITL, hitl_error)]
            ensure_budget!(events.length + projects.fetch("events").length, limit)
            return {"schema" => "ace.hitl.observation/v1",
                    "events" => (wire_events(events) + projects.fetch("events")).sort_by { |row| row["key"] },
                    "settled" => [], "sources" => sources.merge(projects.fetch("sources"))}
          end

          # Bind the restart hint to the exact report, never a global assignment
          # lookup: two projects can use the same assignment id. The owner must
          # still be visible on this observation, even if its revision was ACKed.
          settled = []
          pending = []
          (projection.fetch("events") + projects.fetch("events")).each do |event|
            unless event["type"] == "report"
              pending << event
              next
            end
            role = report_roles.fetch(event["key"], event["role"])
            report = event.merge("role" => role)
            # Only the current private tree can allocate a report. Public
            # references and archived managers belong to settlement history.
            if report_roles.key?(event["key"]) && !active.empty?
              manager, step, complete = report_match(private_managers, report)
              assignment = report["assignment"]
              if manager && active[manager.id]&.include?("process-reports") && !complete &&
                  assignment.is_a?(String) && !assignment.strip.empty? && assignment == step.metadata["assignment"]
                pending << event.merge("commission_report" => true)
                next
              end
            end

            manager, _, complete = report_match(managers, report)
            # A persisted report alone is not proof its continuation ran.
            # Only completed trees suppress historical reports.
            if complete && ([manager] + Array(manager.subtasks)).all? { |task| Ace::Task::Atoms::TaskValidationRules.terminal_status?(task.status.to_s) }
              settled << event
            else
              pending << event
            end
          end

          sources = local.fetch("sources").merge(remote.fetch("sources")).merge(
            Atoms::ObservationSources::HITL => {"status" => "ok"})
          events = local.fetch("events") + remote.fetch("events") + healthy_markers(sources)
          ensure_budget!(pending.length + settled.length + events.length, limit)
          projection.merge("events" => (pending + wire_events(events))
              .sort_by { |row| row["key"] },
            "settled" => settled,
            "sources" => sources.merge(projects.fetch("sources")))
        end

        private

        def report_match(managers, event)
          verdict = Atoms::ReportInterpretation.evaluate(event: event, managers: managers)
          return unless verdict[:manager_ref]
          owners = managers.select { |task| task.id.to_s == verdict[:manager_ref] }
          return unless owners.one?
          manager = owners.first
          steps = Atoms::ReportInterpretation.steps_of(manager).select { |step| step.id.to_s == verdict[:step_ref] }
          return unless steps.one?
          step = steps.first
          receipt = step.metadata["report_receipt"]
          complete = verdict[:status] == :duplicate && receipt.is_a?(Hash) && receipt["key"] == event["key"] &&
            receipt["revision"] == event["revision"] && receipt["cleanup"] == "complete" && receipt["continuation"] == "complete"
          [manager, step, complete]
        end

        # Restart priority is optional, never permission to act. Resolve once
        # per current owner using the intake gate. Missing or invalid policy
        # removes only the hints; semantic revisions remain observable.
        def current_commissions(owner, managers, local)
          return {} unless ENV.key?("ACE_MANAGER_POLICY") &&
            local.dig("sources", Atoms::ObservationSources::OVERSEER_TASKS, "status") == "ok"
          policy = ManagerOperations.active_policy!
          return {} unless policy.fetch("recipient") == owner
          commission = ManagerCommission.new(policy: policy, tasks: @tasks)
          owners = managers.reject(&:subtask?)
          return {} unless owners.map(&:id).uniq.size == owners.size
          owners.each_with_object({}) do |manager, index|
            actions = commission.current_actions(manager)
            index[manager.id] = actions unless actions.empty?
          end
        rescue StandardError
          {}
        end

        def ensure_budget!(count, limit)
          return if count <= limit

          raise ArgumentError, "observation has #{count} rows, exceeding limit #{limit}; increase maxEvents/--limit or archive accepted history before arming eyes"
        end

        # Local owners expose readable keys, whereas eyes consumes the HITL
        # wire envelope (hashed key, revision and a safe id). Normalize only
        # local/remote rows; canonical HITL identities remain untouched.
        def wire_events(rows)
          rows.map do |row|
            key = Digest::SHA256.hexdigest("overseer:#{row.fetch('key')}")
            row.merge("source_key" => row.fetch("key"), "source_id" => row["id"],
              "key" => key, "id" => key)
          end
        end

        # Configured remote observation (8xs.t.pu0.4): the project's own
        # observe.remote pull request and issue lists — never a scan of
        # accessible accounts. No configuration means no remote rows and
        # no remote source to degrade.
        def remote_projection
          entries = Array(@config.dig("observe", "remote", "pull_requests"))
          issues = Array(@config.dig("observe", "remote", "issues"))
          return {"events" => [], "sources" => {}} if entries.empty? && issues.empty?

          @remote_sources.call(pull_requests: entries, issues: issues)
        end

        def health_marker(name, error)
          {"key" => "source:#{name}",
           "revision" => Digest::SHA256.hexdigest("degraded:#{error.class}"),
           "type" => "source-health", "status" => "degraded",
           "error" => "#{error.class}: #{error.message}"}
        end

        # The healthy row shares the degraded row's key. An acknowledged
        # failure can then wake the owner when only source health recovers.
        def healthy_markers(sources)
          sources.filter_map do |name, source|
            next unless source["status"] == "ok"

            {"key" => "source:#{name}", "revision" => Digest::SHA256.hexdigest("ok"),
             "type" => "source-health", "status" => "ok"}
          end
        end
      end
    end
  end
end
