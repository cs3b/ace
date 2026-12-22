# frozen_string_literal: true

require_relative "client"
require_relative "admin"

module Ace::Lab::Auth::ProtectedForgejo
  # The root-only directory contains normal Auth LeaseStore records. Each
  # owner operation is one-shot. The independent deadline unit is armed
  # before the only POST and never consumes commands from the runtime.
  class Owner
    MARGIN = 20
    SCOPE = %w[profile principal origin account repos ttl_minutes].freeze

    def initialize(policy, store:, admin:, guard:, now: -> { Time.now.utc })
      @policy, @store, @admin, @guard, @now = policy, store, admin, guard, now
      @identity = policy.slice(*SCOPE)
      @repos = policy.fetch("repos")
      raise Ace::Lab::Auth::Refusal unless @identity.size == SCOPE.size && @repos.is_a?(Array) &&
        @repos.uniq.size == 2 && @repos == @repos.sort &&
        @repos.all? { |r| r.match?(%r{\A[\w-]+/[\w-]+\z}) } &&
        @repos.count { |r| r.start_with?("#{policy.fetch('account')}/") } == 1 &&
        policy["ttl_minutes"].is_a?(Integer) && policy["ttl_minutes"].between?(1, 60)
    end

    # Authenticated callers can request one assignment per pinned revision.
    # No issuer command accepts a credential, file or remote token ID.
    def call(input)
      raise Ace::Lab::Auth::Refusal unless input.is_a?(Hash) && input.slice(*SCOPE) == @identity && input["protocol"] == PROTOCOL
      action = input.fetch("action")
      extra = {"status" => [], "issue" => %w[task assignment commission], "revoke" => ["id"]}.fetch(action)
      raise Ace::Lab::Auth::Refusal unless input.keys.sort == (SCOPE + extra + %w[action protocol]).sort
      locked do
        case action
        when "status" then {"records" => records.map { |r| view(r) }}
        when "issue" then issue(input)
        when "revoke" then {"record" => view(revoke(load!(input.fetch("id"))))}
        end
      end
    end

    # Called by the supervised, independent host job. The deadline is
    # durable even when the requesting client or sudo process disappeared.
    def deadline(id)
      # Read the durable intent before reporting readiness. The invoking
      # issuer holds the operation lock while it waits on systemd startup.
      load!(id)
      yield if block_given?
      loop do
        delay = locked do
          row = load!(id)
          return if confirmed?(row)
          seconds = row["state"] == "issued" ? remaining(row) : 0
          if row["state"] == "issued" && seconds.positive?
            [seconds, 5].min
          else
            revoke(row)
            return
          end
        end
        sleep(delay)
      end
    end

    # A reboot terminates every previous executor. Revoke its token now,
    # even if the use deadline was later. Never reopen incomplete grants.
    def recover
      failures = []
      locked do
        @store.all.each do |row|
          begin
            revoke(load!(row.fetch("id")))
          rescue StandardError
            failures << true
          end
        end
      end
      raise Ace::Lab::Auth::Error, "remote cleanup remains pending" unless failures.empty?
    end

    private

    def locked
      File.open(@store.dir, File::RDONLY | File::NOFOLLOW) do |dir|
        raise Ace::Lab::Auth::Error unless dir.flock(File::LOCK_EX)
        yield
      end
    end

    def records
      @store.all.map do |r|
        raise Ace::Lab::Auth::Refusal if r["corrupt"]
        load!(r.fetch("id"))
      end
    end

    def load!(id)
      row = @store.load(id)
      raise Ace::Lab::Auth::Refusal unless row["id"] == id && row["token_ref"] == "ace-lab-#{id}" &&
        row["owner"] == @identity && row["role"] == "worker" &&
        row["profile"] == @identity["profile"] && row["principal"] == @identity["principal"] &&
        row["repos"] == @repos && row["commission"].is_a?(Hash)
      if row.dig("cleanup", "result") == "not-issued"
        raise Ace::Lab::Auth::Refusal if row.key?("post_intent") || row.key?("remote_id")
      end
      row
    end

    def remaining(row)
      [Time.iso8601(row.fetch("use_until")) - @now.call,
        row.fetch("boot_deadline") - Process.clock_gettime(Process::CLOCK_BOOTTIME)].min
    end

    def live?(row)
      @store.live?(row, at: @now.call) && remaining(row).positive?
    end

    def view(row)
      row.slice("id", "task", "assignment", "commission", "profile", "principal", "role", "repos",
        "state", "use_until", "provider_expiry", "cleanup").merge("live" => live?(row))
    end

    def issue(input)
      commission = input.fetch("commission")
      task, assignment = input.values_at("task", "assignment")
      raise Ace::Lab::Auth::Refusal unless task.match?(/\A[a-z0-9]{3}\.t\.[a-z0-9]{3}\z/) &&
        assignment.match?(/\A[a-z0-9][a-z0-9_-]{2,63}\z/) &&
        commission.is_a?(Hash) && commission.keys.sort == %w[manager revision role] &&
        %w[worker bootstrap-worker].include?(commission["role"]) &&
        commission["revision"].match?(/\A[a-f0-9]{64}\z/) &&
        commission["manager"].match?(/\A[a-z0-9][a-z0-9.-]{2,80}\z/)
      tickets = @policy.fetch("commissions").select { |t| t.except("expires_at") == commission.merge("task" => task) }
      raise Ace::Lab::Auth::Refusal unless tickets.one? && tickets.first["expires_at"].is_a?(Integer)
      expires = tickets.first["expires_at"]
      previous, others = records.partition { |r| r["commission"] == commission }
      raise Ace::Lab::Auth::Refusal unless others.all? { |r| confirmed?(r) }
      unless previous.empty?
        row = previous.first
        raise Ace::Lab::Auth::Refusal unless previous.one? && row["task"] == task && row["assignment"] == assignment &&
          live?(row) && Time.iso8601(row["use_until"]).to_i <= expires
        return {"record" => view(row)}
      end

      id = "lease-#{SecureRandom.hex(8)}"
      name = "ace-lab-#{id}"
      # Anchor both deadlines before any provider or readiness delay.
      ttl = @identity["ttl_minutes"] * 60
      boot_deadline = Process.clock_gettime(Process::CLOCK_BOOTTIME) + ttl - MARGIN
      until_at = @now.call.to_i + ttl
      raise Ace::Lab::Auth::Refusal if until_at > expires
      Timeout.timeout(10) { @admin.available!(name) }
      # Persist all evidence in the first atomic write, including the
      # deterministic remote name for recovery after a lost response.
      row = @store.create(id: id, profile: @identity["profile"], role: "worker",
        principal: @identity["principal"], task: task, assignment: assignment,
        repos: @repos, use_until: Time.at(until_at - MARGIN).utc.iso8601,
        provider_expiry: nil, token_ref: name,
        owner: @identity, commission: commission, boot_deadline: boot_deadline)
      begin
        raise Ace::Lab::Auth::Refusal unless remaining(row) > 15
        @guard.call(id)
        raise Ace::Lab::Auth::Refusal unless remaining(row) > 15
        row = @store.update(id) { |r| r["post_intent"] = true }
        # Persistence may have stalled. Check both clocks at dispatch too.
        unless remaining(row) > 15
          row = @store.update(id) { |r| r.delete("post_intent") }
          raise Ace::Lab::Auth::Refusal
        end
        remote_id, token = Timeout.timeout(15) { @admin.issue(name, @repos) }
        raise Ace::Lab::Auth::Refusal unless remaining(row).positive?
        row = @store.update(id) do |r|
          r["state"] = "issued"
          r["cleanup_due_at"] = r["use_until"]
          r["remote_id"] = remote_id
        end
        {"record" => view(row), "token" => token}
      rescue StandardError
        revoke(row)
        raise
      end
    end

    def confirmed?(row)
      row["state"] == "revoked" && (row.dig("cleanup", "result") == "not-issued" ||
        (row.dig("cleanup", "result") == "revoked" && row.dig("cleanup", "evidence") == EVIDENCE))
    end

    def revoke(row)
      return row if confirmed?(row)
      id = row.fetch("id")
      if row["state"] == "preparing" && !row.key?("post_intent")
        return @store.update(id) do |r|
          r["state"] = "revoked"
          r["cleanup"] = {"result" => "not-issued", "at" => @now.call.iso8601}
        end
      end
      @store.update(id) { |r| r["state"] = "revoke-pending" }
      remote = Timeout.timeout(15) { @admin.revoke(row.fetch("token_ref"), row["remote_id"]) }
      @store.update(id) do |r|
        r["state"] = "revoked"
        r["remote_id"] = remote
        r["cleanup"] = {"result" => "revoked", "evidence" => EVIDENCE, "at" => @now.call.iso8601}
      end
    end
  end
end
