# frozen_string_literal: true

require "json"
require "digest"
require_relative "worker_lease"
require "ace/assign/molecules/lifecycle_exclusion"
require "ace/task/molecules/git_ignored_path"

module Ace::Overseer::Molecules
  # Only the trusted intake process can call transition. Pi has no mount,
  # command, message type or socket for it. A HITL report never calls it.
  class ManagerCommission
    OPERATIONS = %w[delegate handoff process-reports].freeze
    ROLES = [%w[worker reviewer integrator], %w[bootstrap-worker bootstrap-verifier]].freeze
    FIELD = "owner_commission"

    def initialize(policy:, tasks:)
      @policy, @tasks = policy, tasks
    end

    def transition(input)
      refuse! unless @policy["issuer_uid"] == Process.uid && @policy["root"] == Dir.pwd &&
        @policy["expires_at"] > Time.now.to_i && input.is_a?(Hash) && input["owner"] == @policy["recipient"]
      refuse! unless input["manager"].is_a?(String) && input["manager"].match?(/\A[a-z0-9][a-z0-9.-]{2,80}\z/)
      Ace::Assign::Molecules::LifecycleExclusion.new(repo_root: @policy["root"]).with_exclusive("manager:#{input["manager"]}") do
        transition_locked(input)
      end
    end

    private def transition_locked(input)
      owners = @tasks.list(in_folder: "_overseer").select { |row| row.id == input["manager"] && !row.subtask? }
      refuse! unless owners.one? && Ace::Task::Molecules::GitIgnoredPath.ignored_task?(owners.first)
      manager = owners.first
      if input["operation"] == "revoke"
        refuse! unless input.keys.sort == %w[manager operation owner revision] &&
          manager.metadata.dig(FIELD, "state") == "active" && input["revision"] &&
          input["revision"] == manager.metadata.dig(FIELD, "revision")
        WorkerLease.new(policy: @policy).cancel!(manager) if @policy.key?("worker_lease")
        record = {"state" => "revoked", "revision" => Digest::SHA256.hexdigest("revoked/" + input["revision"])}
      else
        task = project_task(manager)
        refuse! unless task && allowed?(manager, task)
        # Each decision consumes the exact previous owner revision.
        # Revocation cannot restore the authorization input it replaced.
        binding = digest(manager, task)
        revision = Digest::SHA256.hexdigest(JSON.generate([binding, manager.metadata[FIELD]]))
        if input["operation"] == "inspect" && input.keys.sort == %w[manager operation owner]
          return {"manager" => manager.id, "task" => task.id, "revision" => revision}
        end
        refuse! if @policy.key?("worker_lease") && manager.metadata.dig(FIELD, "state") == "active"
        actions = input["actions"]
        expiry = input["expires_at"]
        refuse! unless input.keys.sort == %w[actions expires_at manager operation owner revision task] &&
          input["operation"] == "authorize" && input["task"] == task.id && input["revision"] == revision &&
          expiry.is_a?(Integer) && expiry.between?(Time.now.to_i + 1, @policy["expires_at"]) &&
          actions.is_a?(Array) && !actions.empty? && (actions - OPERATIONS).empty?
        record = {"state" => "active", "binding" => binding, "revision" => revision, "actions" => actions.uniq, "expires_at" => expiry}
      end
      refuse! unless @tasks.update(manager.id, set: {FIELD => record})
      record
    end

    def project_task(manager)
      ref = manager.metadata["project_task"]
      return unless ROLES.include?(manager.metadata["roles"]) && ref.is_a?(String) &&
        ref.match?(/\A[a-z0-9][a-z0-9.-]{2,80}\z/)
      task = @tasks.show(ref)
      task if task&.id == ref && !task.subtask?
    end

    # Under the manager and task lifecycle exclusions only. A new task
    # worktree is the sole permitted change to the authorized task.
    def provision(manager, task)
      refuse! unless actions(manager, task).include?("delegate")
      verify_checkout!(manager, task, expected(task)) if task.metadata.key?("worktree")
      expected(task) # reject unsupported layouts before provisioning
      worktree = yield
      fresh = project_task(manager)
      refuse! unless fresh && fresh.id == task.id && allowed?(manager, fresh)
      verify_checkout!(manager, fresh, worktree.fetch(:worktree_path))
      if worktree[:created]
        prior = fresh.dup
        prior.metadata = fresh.metadata.except("worktree")
        refuse! if task.metadata.key?("worktree") || !actions(manager, prior).include?("delegate") ||
          worktree[:branch] != fresh.metadata.dig("worktree", "branch")
        updated = manager.metadata.fetch(FIELD).merge("binding" => digest(manager, fresh))
        refuse! unless @tasks.update(manager.id, set: {FIELD => updated})
      else
        refuse! unless actions(manager, fresh).include?("delegate")
      end
      worktree
    end

    def verify_checkout!(manager, task, path)
      root = @policy.fetch("root")
      meta = task.metadata.fetch("worktree")
      refuse! unless path == expected(task) && File.realpath(path) == path &&
        File.expand_path(meta.fetch("path"), root) == path &&
        [nil, path].include?(manager.metadata["worktree"])
      # Check both sides of Git's linked worktree registration and branch.
      entry = File.read(File.join(path, ".git"), 4096).chomp.delete_prefix("gitdir: ")
      refuse! unless File.dirname(entry) == File.join(root, ".git/worktrees") &&
        File.realpath(entry) == entry && File.read(File.join(entry, "gitdir"), 4096).chomp == File.join(path, ".git") &&
        File.read(File.join(entry, "HEAD"), 4096).chomp == "ref: refs/heads/#{meta.fetch("branch")}"
    rescue SystemCallError, KeyError, TypeError
      refuse!
    end

    private def expected(task)
      refuse! unless task.id.match?(/\A[a-z0-9]{3}\.t\.[a-z0-9]{3}\z/)
      root = @policy.fetch("root")
      refuse! unless Dir.pwd == root
      source = File.join(root, ".ace/git/worktree.yml")
      refuse! if File.symlink?(source)
      data = File.file?(source) ? YAML.safe_load_file(source, aliases: false) : {}
      config = Ace::Git::Worktree::Models::WorktreeConfig.new(data, root)
      refuse! unless config.root_path == ".ace-wt" && %w[t.{task_id} ace-t.{task_id}].include?(config.directory_format)
      parent = File.join(root, ".ace-wt")
      refuse! if File.symlink?(parent)
      File.join(parent, config.format_directory(id: task.id, title: task.title))
    end

    # Cheap negative filter for paging. Only actions verifies the binding.
    def candidate?(manager)
      @policy["hold"] == false && active_actions(manager).intersect?(%w[delegate handoff])
    end

    def current_actions(manager)
      return [] if active_actions(manager).empty?
      actions(manager, project_task(manager))
    end

    def actions(manager, task)
      actions = active_actions(manager)
      return [] unless task && !actions.empty? && allowed?(manager, task) &&
        manager.metadata[FIELD]["binding"] == digest(manager, task)
      actions
    end

    private

    def active_actions(manager)
      record = manager.metadata[FIELD]
      return [] unless record.is_a?(Hash) && record["state"] == "active" &&
        record["expires_at"].is_a?(Integer) && record["expires_at"] > Time.now.to_i &&
        record["actions"].is_a?(Array) && (record["actions"] - OPERATIONS).empty?
      record["actions"]
    end

    def allowed?(manager, task)
      root = manager.metadata["project_root"]
      @policy["hold"] == false && (!root || root == @policy["root"]) &&
        task.metadata["roles"] == manager.metadata["roles"] &&
        Ace::Task::Molecules::GitIgnoredPath.ignored_task?(manager) &&
        [manager, task].all? { |record| %w[pending in-progress].include?(record.status.to_s) } &&
        [manager, task, *Array(manager.subtasks)].none? do |record|
          record.status.to_s == "blocked" || record.metadata.any? do |key, value|
            value && key.to_s.match?(/\A(?:hold|launch_hold|external|unintended_continuation)(?:_|\z)/)
          end
        end
    end

    # Mutable queue progress and execution receipts must not invalidate an
    # authorized handoff. A different goal, project, role, owner or dependency does.
    def digest(manager, task)
      scope = @policy.values_at("root", "recipient", "role", "issuer_uid")
      scope << @policy["worker_lease"] if @policy.key?("worker_lease")
      immutable = [manager.id, manager.title, manager.content, manager.dependencies, manager.metadata["roles"],
        task.id, task.title, task.content, task.dependencies, task.metadata.reject { |key, _| key == "status" }]
      Digest::SHA256.hexdigest(JSON.generate([scope, immutable]))
    end

    def refuse!
      raise Ace::Overseer::Error, "invalid owner commission"
    end
  end
end
