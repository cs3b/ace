# frozen_string_literal: true

require "json"
require "digest"
require "ace/hitl/molecules/event_observation"
require_relative "manager_commission"

module Ace::Overseer::Molecules
  # The private task owner and HITL own the identifiers and revisions. The
  # manager can select a current record, never supply a command or a path.
  class ManagerOperations
    PAGE_SIZE = 8
    ROLES = ManagerCommission::ROLES

    def initialize(policy:, tasks: Ace::Task::Organisms::TaskManager.new,
      events: Ace::Hitl::Molecules::EventObservation.new, launcher: CoworkerLauncher.new,
      dispatch: Ace::Overseer::Organisms::WorkOnOrchestrator.new,
      handoff: Ace::Overseer::Organisms::HandoffOrchestrator.new)
      @policy, @tasks, @events, @launcher = policy, tasks, events, launcher
      @dispatch, @handoff = dispatch, handoff
      @commissions = ManagerCommission.new(policy: policy, tasks: tasks)
    end

    # Used for continuations too, including a report arriving during a hold.
    def self.active_policy!(observe: false)
      path = ENV.fetch("ACE_MANAGER_POLICY")
      policy = File.open(path, File::RDONLY | File::NOFOLLOW | File::NONBLOCK) do |f|
        stat = f.stat
        raise Ace::Overseer::Error, "manager policy unavailable" unless stat.file? &&
          [0, Process.uid].include?(stat.uid) && (stat.mode & 0o777) == 0o600 && stat.size <= 65_536
        JSON.parse(f.read(65_537), allow_duplicate_key: false)
      end
      unless Digest::SHA256.hexdigest(JSON.generate(policy)) == ENV.fetch("ACE_MANAGER_DIGEST") &&
          policy["root"] == Dir.pwd && policy["expires_at"] > Time.now.to_i && (observe || policy["hold"] == false)
        raise Ace::Overseer::Error, "manager operations held"
      end
      policy
    end

    def self.guard!(manager_id: nil, config: nil, worktree_path: nil, action: "process-reports")
      return unless ENV.key?("ACE_MANAGER_POLICY")

      operations = new(policy: active_policy!)
      owner = operations.authorize!(manager_id, config, action)
      operations.verify_checkout!(owner, config, worktree_path) if config
      owner
    end

    def authorize!(manager_id, config, action = "process-reports")
      matches = managers.select do |owner|
        if config
          owner.metadata["project_task"] == config.task && Array(owner.subtasks).any? do |step|
            step.metadata["assignment"] == config.assignment && step.metadata["role"] == config.role &&
              %w[pending in-progress].include?(step.status.to_s)
          end
        else
          owner.id == manager_id
        end
      end
      refuse! unless matches.one?
      roles = matches.first.metadata["roles"]
      if config
        refuse! unless roles.is_a?(Array) && roles.include?(config.role)
        action = roles.first == config.role ? "delegate" : "handoff"
      end
      refuse! unless task_row(matches.first)["actions"].include?(action)
      matches.first
    end

    def verify_checkout!(owner, config, path)
      steps = owner.subtasks.select { |step| step.metadata["assignment"] == config.assignment }
      refuse! unless steps.one? && steps.first.metadata["worktree"] == path && owner.metadata["worktree"] == path
      @commissions.verify_checkout!(owner, @commissions.project_task(owner), path)
    end

    def call(request)
      case request.fetch("action")
      when "intake"
        page = request.fetch("page", 0)
        refuse! unless page.is_a?(Integer) && page.between?(0, 999)
        rows = incoming.values
        owners = managers.reject { |manager| %w[done skipped cancelled].include?(manager.status.to_s) }
        if request.key?("id")
          rows.select! { |row| row.id == request["id"] }
          owners.select! { |row| row.id == request["id"] }
        end
        events = recent(rows, page).map { |event| event_row(event) }
        # Only an exact lookup can suggest a separate, revision-checked read.
        # Overviews and manager grants never prompt reading the inbox.
        if request.keys.sort == %w[action id] && owners.empty? && events.one?
          row = events.first
          if unbound_report?(row, request["id"])
            row["read_request"] = row.slice("id", "revision").merge("action" => "read")
          end
        end
        {"events" => events,
         "tasks" => task_page(owners, page),
         "more" => [owners.size, rows.size].max > (page + 1) * PAGE_SIZE}
      when "read"
        event = incoming.fetch(request.fetch("id")) { refuse! }
        row = event_row(event)
        refuse! unless row["revision"] == request["revision"] && !event.metadata["secret"]
        row["truncated"] = true if row["type"] == "report" && event.content.to_s.size > 4096
        row.merge("content" => event.content.to_s[0, 4096], "answer" => event.answer.to_s[0, 4096],
          "questions" => Array(event.questions).map { |q| q.to_s[0, 1024] }.first(8))
      when "question", "report"
        escalate(request)
      when "delegate", "handoff"
        @launcher.ready!
        manager = managers.find { |task| task.id == request.fetch("id") } || refuse!
        row = task_row(manager)
        refuse! unless row["revision"] == request["revision"] && row["actions"].include?(request["action"])
        params = {task_ref: row.fetch("project_task"), manager_ref: manager.id, runtime: "herdr"}
        result = (request["action"] == "delegate" ? @dispatch : @handoff).call(**params)
        {"task" => row["project_task"], "manager" => manager.id, "assignment" => result[:assignment_id],
          "status" => result[:status] || (result[:execution] ? "running" : "unconfirmed")}
      else refuse!
      end
    end

    private

    # Keep both groups newest-first. Resolve project tasks only for plausible
    # commissions and the requested page, never the entire inactive backlog.
    def task_page(owners, page)
      eligible = []
      other = []
      resolved = {}
      newest_first(owners).each do |owner|
        resolved[owner.id] = task_row(owner) if @commissions.candidate?(owner)
        if resolved[owner.id]&.fetch("eligible")
          eligible << owner
          break if eligible.size == (page + 1) * PAGE_SIZE
        else
          other << owner
        end
      end
      recent = (eligible + other).slice(page * PAGE_SIZE, PAGE_SIZE) || []
      recent.map { |owner| resolved.fetch(owner.id) { task_row(owner) } }
    end

    def recent(rows, page)
      newest_first(rows).slice(page * PAGE_SIZE, PAGE_SIZE) || []
    end

    def newest_first(rows)
      rows.sort_by { |row| [row.respond_to?(:created_at) ? row.created_at.to_i : 0, row.id.to_s] }
        .reverse
    end

    def managers
      rows = @tasks.list(in_folder: "_overseer").reject(&:subtask?)
      refuse! unless rows.map(&:id).uniq.size == rows.size
      rows
    end

    def task_row(manager)
      task = @commissions.project_task(manager)
      actions = @commissions.actions(manager, task)
      revision = [manager, task, *Array(manager.subtasks)].compact.map do |record|
        [record.id, record.status, record.title, record.content, record.dependencies, record.metadata]
      end
      {"id" => manager.id, "title" => manager.title.to_s[0, 256], "status" => manager.status,
       "project_task" => task&.id, "actions" => actions, "eligible" => !(actions & %w[delegate handoff]).empty?,
       "steps" => Array(manager.subtasks).first(8).map { |step| {"role" => step.metadata["role"], "status" => step.status} },
       "revision" => Digest::SHA256.hexdigest(JSON.generate(revision))}
    end

    def incoming
      rows = @events.incoming_events(scope: "all", owner: @policy.fetch("recipient"))
      index = rows.to_h { |event| [event.id, event] }
      refuse! unless index.size == rows.size
      index
    end

    def unbound_report?(row, id)
      row["type"] == "report" && row["status"] == "recorded" && row["restricted"] == false &&
        row.fetch("task").nil? && row.fetch("assignment").nil? && row["id"] == id &&
        /\A[a-zA-Z0-9][a-zA-Z0-9:._-]{0,63}\z/.match?(id) && !/\A[a-f0-9]{64}\z/.match?(id) &&
        /\A[a-f0-9]{64}\z/.match?(row["revision"])
    end

    def event_row(event)
      @events.project(event).slice("id", "revision", "type", "status", "task", "assignment").merge("restricted" => !!event.metadata["secret"])
    end

    def escalate(request)
      text = request.fetch("text")
      refuse! unless text.is_a?(String) && text.bytesize.between?(1, 2000) && !text.match?(/[[:cntrl:]]/)
      options = request["action"] == "question" ? {type: "question", kind: "decision", questions: [text]} :
        {type: "report", result: "success", body: [text]}
      event = Ace::Hitl::Organisms::HitlManager.new.create("Manager update",
        to: @policy.fetch("captain"), **options)
      outcome = Ace::Hitl::Organisms::HitlSender.new.send(event.id, scope: "current")
      {"id" => event.id, "delivered" => outcome.all_delivered?}
    end

    def refuse!
      raise Ace::Overseer::Error, "manager request outside active commission"
    end
  end
end
