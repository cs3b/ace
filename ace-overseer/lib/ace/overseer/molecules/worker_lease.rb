# frozen_string_literal: true

require "ace/lab/auth"
require "etc"
require "time"
require "tempfile"
require_relative "worker_checkout"

module Ace::Overseer::Molecules
  # The host supplies a single fixed policy slot per worker role. All
  # lease transitions run outside Pi under an exclusive lock on its parent.
  class WorkerLease
    ROLES = %w[worker bootstrap-worker].freeze
    REQUIRED_EVIDENCE = "forgejo-delete-204-v1"

    def self.current
      return unless ENV.key?("ACE_MANAGER_POLICY")
      policy = ManagerOperations.active_policy!(observe: true)
      return unless policy.key?("worker_lease")
      new(policy: policy)
    end

    def initialize(policy:, manifest: Ace::Lab::Molecules::InstallManifestLoader.load,
      auth: nil)
      @policy, @auth, @root = policy, auth || Ace::Lab::Auth::Service.new, policy.fetch("root")
      @settings = policy.fetch("worker_lease")
      scopes = ([manifest["coordinator"]] + manifest.fetch("projects")).compact
      entries = scopes.select { |entry| entry["path"] == @root }
      refuse! unless entries.one?
      @slot = entries.first.fetch("environment_files").fetch("worker")
      @dir = File.dirname(@slot)
      @claim = File.join(@dir, "worker-owner.json")
      runtime = manifest.fetch("session_runtime")
      @socket = runtime.dig("herdr", "socket")
      protected_paths = scopes.map { |s| s.fetch("path") } +
        ["/usr", manifest.dig("gemset", "gem_home"), runtime["credentials"], *runtime.fetch("path")]
      refuse! unless File.basename(@slot) == "worker.json" && File.realpath(@dir) == @dir &&
        File.stat(@dir).uid == Process.uid && (File.stat(@dir).mode & 0o777) == 0o700 &&
        protected_paths.none? { |p| p == @dir || @dir.start_with?("#{p}/") || p.start_with?("#{@dir}/") }
      @profile = @settings.fetch("profile")
      @repos = @settings.values_at("repo", "fork").sort
      @principal = Etc.getpwuid(Process.uid).name
      profile = @auth.config.fetch("profiles").fetch(@profile)
      refuse! unless profile.fetch("provider") == "forgejo" && profile.fetch("roles") == ["worker"] &&
        profile.fetch("principals") == [@principal] && profile.fetch("repos").sort == @repos &&
        profile.fetch("expiry_mode") == "host-revoke" && profile.fetch("scopes") == ["write:repository"] &&
        @repos.uniq.size == 2 && @repos.all? { |r| r.match?(%r{\A[\w-]+/[\w-]+\z}) } &&
        @settings.fetch("fork").split("/").first == @settings.fetch("account") &&
        @settings.fetch("origin").match?(%r{\Ahttps://[a-zA-Z0-9.-]+(?::[0-9]+)?\z}) &&
        profile.fetch("issuer").values_at("url", "account") == @settings.values_at("origin", "account") &&
        @settings.fetch("base").match?(%r{\A[\w-][\w./-]*\z})
      if profile.fetch("issuer").key?("mode")
        require "ace/lab/auth/protected_forgejo/client"
        @auth = Ace::Lab::Auth::ProtectedForgejo::Client.new(@auth.config, @profile)
        @protected = true
      elsif !auth
        # The installed manager never gets an administrator password.
        refuse!
      end
      compatible!
      @ttl = profile.fetch("ttl_minutes")
      protected_paths << @dir
      [@auth.config["credentials_dir"] || Ace::Lab::Auth::Service::DEFAULT_CREDENTIALS_DIR,
       @auth.config["leases_dir"] || Ace::Lab::Auth::Service::DEFAULT_LEASES_DIR,
       (@protected ? @auth.endpoint : profile.fetch("issuer").fetch("password_file"))].each do |source|
        parent = source
        parent = File.dirname(parent) until File.exist?(parent) || File.dirname(parent) == parent
        refuse! unless File.expand_path(source) == source && File.realpath(parent) == parent &&
          protected_paths.none? { |base| source == base || source.start_with?("#{base}/") }
      end
      @issuer = Digest::SHA256.hexdigest(JSON.generate([profile, @auth.config.values_at("leases_dir", "credentials_dir")]))
    rescue StandardError
      refuse!
    end

    def activate!(manager, config, worktree, existing: nil)
      locked do |record|
        grant = manager.metadata.fetch(ManagerCommission::FIELD)
        deadline = [grant.fetch("expires_at"), @policy.fetch("expires_at")].min
        refuse! unless @policy["hold"] == false && grant["state"] == "active" && grant.fetch("actions").include?("delegate") &&
          deadline > Time.now.to_i && manager.metadata["worktree"] == worktree &&
          manager.metadata["project_task"] == config.task && ROLES.include?(config.role) &&
          config.assignment.match?(/\A[a-z0-9][a-z0-9_-]{2,63}\z/) &&
          config.task.match?(/\A[a-z0-9]{3}\.t\.[a-z0-9]{3}\z/) &&
          File.dirname(worktree) == File.join(@root, ".ace-wt") && File.realpath(worktree) == worktree &&
          ["t.#{config.task[-3..]}", "ace-t.#{config.task[-3..]}"].include?(File.basename(worktree))
        checkout = WorkerCheckout.new(root: @root, worktree: worktree)
        identity = checkout.identity
        scope = @settings.slice("repo", "fork", "origin", "account", "base").merge(
          "role" => "worker", "commission" => config.role, "assignment" => config.assignment,
          "task" => config.task, "worktree" => worktree, "manager" => manager.id, "issuer" => @issuer,
          "revision" => grant.fetch("revision"), "binding" => grant.fetch("binding"), "profile" => @profile,
          "provider" => @policy.fetch("provider"), "checkout" => identity, "branch" => identity.fetch("branch"))
        refuse! if record && record.slice(*scope.keys) != scope
        claim = ownership
        refuse! if claim && (!record || claim.slice(*scope.keys) != scope)
        refuse! if record && record["lease"] && (!claim || claim["lease"] != record["lease"])
        # A missing or replaced slot cannot supersede a prior live or
        # uncertain lease. Only the exact preparing correlation may recover.
        outstanding = @auth.status.filter_map do |row|
          refuse! if row["corrupt"]
          next unless row["profile"] == @profile
          if row["state"] == "revoked"
            refuse! unless confirmed?(row)
            next
          end
          refuse! unless record && row.values_at("task", "assignment", "role", "principal", "repos") ==
            [config.task, config.assignment, "worker", @principal, @repos]
          row.fetch("id")
        end
        refuse! if outstanding.size > 1 || (record && record["lease"] && outstanding != [record["lease"]])
        if record && record["state"] == "active"
          refuse! if existing && existing["lease"] != record["lease"]
          verify!(record)
          next record.fetch("lease")
        end
        refuse! if existing || (record && record["state"] != "preparing") || deadline < Time.now.to_i + @ttl * 60 + 1
        scope["lifetime"] = idle_lifetime!(record)
        pending = scope.merge("state" => "preparing")
        write(@slot, pending) unless record
        write(@claim, pending) unless claim
        git = provision(checkout, scope)
        authority = if @protected
          {commission: {"manager" => manager.id, "revision" => grant.fetch("revision"), "role" => config.role}}
        else
          {}
        end
        lease = @auth.request(profile_name: @profile, role: "worker", task: config.task,
          assignment: config.assignment, repos: @repos, ttl_minutes: @ttl, **authority)
        expiry = Time.iso8601(lease.fetch("use_until")).to_i
        refuse! if expiry > deadline
        active = scope.merge("state" => "active", "lease" => lease.fetch("id"), "git" => git,
          "credential" => credential(lease.fetch("id")), "expires_at" => expiry)
        verify!(active)
        # This protected record outlives the routing file through
        # remote cleanup and the durable native retirement receipt.
        write(@claim, active.merge("state" => "reserved"))
        write(@slot, active)
        lease.fetch("id")
      end
    end

    # Preserve the native executor if a previous runtime recorded an
    # ambiguous cleanup. Remote expiry alone does not retire the sandbox.
    def preflight_retirement!(execution)
      compatible!
      row = @auth.status(lease_id: execution.fetch("lease"))
      refuse! unless row.values_at("profile", "role", "assignment", "principal", "repos") ==
        [@profile, "worker", execution.fetch("assignment"), @principal, @repos]
      refuse! unless %w[issued revoke-pending].include?(row["state"]) ||
        (confirmed?(row) && row.dig("cleanup", "result") == "revoked")
    rescue StandardError
      refuse!
    end

    # Invoked by the authenticated owner under the manager exclusion.
    # Revoke first. An uncertain terminal must keep the slot occupied.
    def cancel!(manager)
      record = revoke!(manager: manager.id, task: manager.metadata.fetch("project_task"))
      return verify_idle!(manager) unless record
      refuse! unless @socket && manager.metadata["worktree"] == record["worktree"] &&
        manager.metadata.dig(ManagerCommission::FIELD, "revision") == record["revision"] &&
        manager.metadata["project_task"] == record["task"]
      executor = Ace::Herdr::Molecules::HerdrExecutor.new(config: {"socket" => @socket, "toolchain" => "installed"})
      CoworkerLauncher.new(executor: executor).retire(worktree_path: record["worktree"], assignment: record["assignment"])
      locked do |remaining|
        refuse! if [remaining, ownership].compact.any? { |row| row["lease"] == record["lease"] }
      end
    end

    # Cancel route access before a remote revoke. An unresolved revocation
    # retains the slot. Only confirmed native retirement can free it.
    def revoke!(manager: nil, task: nil, execution: nil)
      locked do |record|
        claim = ownership
        if claim
          # Never re-enable a missing slot. Recover only the authority
          # needed to revoke the exact lease and retire its executor.
          refuse! if record && record.except("state") != claim.except("state") &&
            !(record["state"] == "preparing" && claim.slice(*record.keys).except("state") == record.except("state"))
          record = claim
        end
        if !record || (manager && record["manager"] != manager)
          refuse! if execution || !task
          # A commission may legitimately have no worker assignment.
          # An orphan lease for this task is not such a commission.
          @auth.status.each do |row|
            refuse! if row["corrupt"]
            next unless row["profile"] == @profile && row["task"] == task
            refuse! unless confirmed?(row)
          end
          next
        end
        refuse! unless record["issuer"] == @issuer && record["profile"] == @profile
        if execution
          refuse! unless execution["assignment"] == record["assignment"] && execution["lease"] == record["lease"] &&
            execution["role"] == record["commission"] && execution["state"] == "retiring"
        end
        write(@slot, record.merge("state" => "revoking"))
        leases = @auth.status.select do |item|
          refuse! if item["corrupt"]
          item.values_at("profile", "role", "task", "assignment") == record.values_at("profile", "role", "task", "assignment")
        end
        # Assignment IDs can survive reauthorization. Only the exact
        # commission may own a preparing claim, and only its allocated ID
        # may be retired. Verify history separately after remote cleanup.
        history = []
        if @protected
          leases, history = leases.partition { |row| matches_commission?(row, record) }
          refuse! if leases.size > 1
        end
        refuse! if record["lease"] && leases.none? { |row| row["id"] == record["lease"] }
        leases.each do |row|
          refuse! unless row["principal"] == @principal && row["repos"] == @repos
          # A failed guard can close an unallocated preparing claim before
          # POST. Never accept this outcome for a lease or an executor.
          if @protected && row.dig("cleanup", "result") == "not-issued"
            refuse! unless !execution && !record["lease"] && record["state"] == "preparing" && confirmed?(row)
            next
          end
          result = @auth.revoke(lease_id: row.fetch("id"))
          status = @auth.status(lease_id: row["id"])
          refuse! unless result == :revoked && confirmed?(status)
          refuse! if record["lease"] == row["id"] && status.dig("cleanup", "result") != "revoked"
        end
        refuse! unless history.all? do |row|
          row["principal"] == @principal && row["repos"] == @repos && confirmed?(row)
        end
        if execution || !record["lease"]
          idle_lifetime!(record)
          yield if block_given?
          File.unlink(@slot)
          File.unlink(@claim) if claim
          nil
        else
          write(@slot, record.merge("state" => "revoked"))
          record
        end
      end
    end

    private

    # A missing route and a clean Auth store alone cannot attest to a
    # native exit. Correlate any allocated worker with its host receipt.
    def verify_idle!(manager)
      Array(manager.subtasks).each do |step|
        role = step.metadata["role"]
        next unless ROLES.include?(role) && step.metadata["assignment"]
        root = manager.metadata.fetch("worktree")
        path = File.join(root, Ace::Coworker::Organisms::StartConfigWriter::PREPARE_DIR, "#{role}.yml")
        refuse! unless File.dirname(root) == File.join(@root, ".ace-wt") && File.realpath(path) == path &&
          File.file?(path) && File.stat(path).nlink == 1
        document = YAML.safe_load_file(path, permitted_classes: [Date, Time], aliases: false)
        refuse! unless document.values_at("assignment", "role", "task") ==
          [step.metadata["assignment"], role, manager.metadata.fetch("project_task")]
        next unless document.key?("execution")
        receipt = document.fetch("execution")
        refuse! unless receipt.values_at("assignment", "role", "state") == [step.metadata["assignment"], role, "retired"]
        if receipt["lease"]
          row = @auth.status(lease_id: receipt["lease"])
          refuse! unless confirmed?(row) && row.dig("cleanup", "result") == "revoked" &&
            row["assignment"] == receipt["assignment"] && row["profile"] == @profile
        end
      end
      nil
    rescue StandardError
      refuse!
    end

    # The directory lock serializes host changes. This second lock is
    # held by the live namespace independently of Herdr and Auth.
    def idle_lifetime!(record)
      flags = File::RDONLY | File::NOFOLLOW | File::NONBLOCK
      flags |= File::CREAT unless record
      File.open(File.join(@dir, "worker.lock"), flags, 0o600) do |file|
        stat = file.stat
        identity = "#{stat.dev}:#{stat.ino}"
        refuse! unless stat.file? && stat.nlink == 1 && stat.uid == Process.uid &&
          (stat.mode & 0o777) == 0o600 && (!record || record["lifetime"] == identity) &&
          file.flock(File::LOCK_EX | File::LOCK_NB)
        identity
      end
    end

    def ownership
      refuse! if File.symlink?(@claim)
      read(@claim) if File.exist?(@claim)
    end

    def matches_commission?(row, record)
      row["commission"] == {"manager" => record["manager"], "revision" => record["revision"],
        "role" => record["commission"]} && (!record["lease"] || record["lease"] == row["id"])
    end

    def confirmed?(row)
      result = row.dig("cleanup", "result")
      proof = result == "not-issued" || (result == "revoked" && row.dig("cleanup", "evidence") == REQUIRED_EVIDENCE)
      row["state"] == "revoked" && proof && !File.exist?(credential(row.fetch("id")))
    end

    # Version pins alone cannot distinguish builds of the same gem.
    def compatible!
      refuse! unless @auth.respond_to?(:revocation_evidence) &&
        @auth.revocation_evidence(profile_name: @profile) == REQUIRED_EVIDENCE
    end

    def locked
      compatible!
      File.open(@dir, File::RDONLY | File::NOFOLLOW) do |directory|
        refuse! unless directory.flock(File::LOCK_EX)
        refuse! if File.symlink?(@slot)
        yield(File.exist?(@slot) ? read(@slot) : nil)
      ensure
        directory.fsync
      end
    rescue StandardError
      refuse!
    end

    def verify!(record)
      lease = @auth.status(lease_id: record.fetch("lease"))
      refuse! if @protected && !matches_commission?(lease, record)
      refuse! unless lease["live"] && lease["state"] == "issued" && !lease.key?("execution") &&
        lease.values_at("profile", "role", "task", "assignment", "principal", "repos") ==
          [@profile, "worker", record["task"], record["assignment"], @principal, @repos] &&
        record["expires_at"] == Time.iso8601(lease.fetch("use_until")).to_i && record["expires_at"] > Time.now.to_i &&
        record["credential"] == credential(lease.fetch("id")) && File.realpath(record["credential"]) == record["credential"]
      stat = File.stat(record["credential"])
      refuse! unless stat.file? && stat.nlink == 1 && stat.uid == Process.uid && (stat.mode & 0o777) == 0o400
    end

    def credential(id)
      dir = @auth.config["credentials_dir"] || Ace::Lab::Auth::Service::DEFAULT_CREDENTIALS_DIR
      Ace::Lab::Auth::CredentialHandoff.new(dir, recipient: @principal).path(id)
    end

    def provision(checkout, scope)
      dir = File.join(@dir, scope.fetch("assignment"))
      git = File.join(dir, "git")
      marker = File.join(dir, "owner.json")
      identity = scope.slice("manager", "worktree", "task", "assignment", "checkout", "issuer", "commission")
      if File.exist?(dir)
        refuse! unless File.realpath(dir) == dir && read(marker) == identity && File.realpath(git) == git
      else
        Dir.mktmpdir(".worker-", @dir) do |tmp|
          staging = File.join(tmp, "assignment")
          Dir.mkdir(staging, 0o700)
          checkout.prepare(File.join(staging, "git"), scope.fetch("checkout"),
            "#{scope['origin']}/#{scope['repo']}.git", account: scope.fetch("account"))
          write(File.join(staging, "owner.json"), identity)
          File.rename(staging, dir)
        end
      end
      git
    end

    def read(path)
      File.open(path, File::RDONLY | File::NOFOLLOW | File::NONBLOCK) do |file|
        stat = file.stat
        refuse! unless stat.file? && stat.nlink == 1 && stat.uid == Process.uid && (stat.mode & 0o777) == 0o600
        JSON.parse(file.read(65_536), allow_duplicate_key: false)
      end
    end

    def write(path, value)
      Tempfile.create(".worker-", File.dirname(path)) do |f|
        f.write(JSON.generate(value))
        f.flush
        f.fsync
        File.rename(f.path, path)
        File.open(File.dirname(path), &:fsync)
      end
    end

    def refuse!
      raise Ace::Overseer::Error, "worker lease handoff unconfirmed"
    end
  end
end
