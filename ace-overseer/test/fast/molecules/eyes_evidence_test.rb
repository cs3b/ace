# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/overseer/molecules/eyes_evidence"

class EyesEvidenceTest < Minitest::Test
  EVIDENCE = Ace::Overseer::Molecules::EyesEvidence

  def setup
    @identity = {"pid" => 123, "started_at" => "linux:01234567-89ab-cdef-0123-456789abcdef:12345"}
    @args = {root: "/lab/ace", process: @identity, prompt: "first turn", required_sources: %w[tasks hitl], now_ms: 20_000}
    @branch = [
      {"type" => "custom", "customType" => "ace-wake-eyes-binding", "data" => {"ownerCwd" => "/lab/ace",
        "process" => {"pid" => 123, "startedAt" => @identity["started_at"]}}},
      {"type" => "message", "timestamp" => "1970-01-01T00:00:10.000Z", "message" => {"role" => "user", "content" => [{"type" => "text", "text" => "first turn"}]}},
      {"type" => "message", "message" => {"role" => "assistant", "stopReason" => "toolUse"}},
      {"type" => "message", "message" => {"role" => "assistant", "stopReason" => "stop"}},
      {"type" => "custom", "customType" => "ace-wake-eyes", "data" => {
        "ownerCwd" => "/lab/ace", "enabled" => true, "retired" => false, "breaker" => nil, "errors" => 0,
        "config" => {"intervalSeconds" => 30, "maxObservationsPerHour" => 120, "timeoutMs" => 60_000},
        "observerEvidence" => {"process" => {"pid" => 123, "startedAt" => @identity["started_at"]},
                               "observedAt" => 19_000, "sources" => {"tasks" => "ok", "hitl" => "ok"}}
      }}
    ]
  end

  def ready?(branch = @branch, **overrides)
    EVIDENCE.ready?(branch: branch, **@args.merge(overrides))
  end

  def test_accepts_a_fresh_healthy_observation_after_the_first_turn
    assert ready?
  end

  def test_accepts_exact_darwin_identity_and_rejects_mismatched_or_invalid_birth
    @identity["started_at"] = "darwin:1794000000:123456"
    @branch.first["data"]["process"]["startedAt"] = @identity["started_at"]
    @branch.last["data"]["observerEvidence"]["process"]["startedAt"] = @identity["started_at"]
    assert ready?
    refute ready?(process: @identity.merge("started_at" => "darwin:1794000000:123457"))
    refute ready?(process: @identity.merge("started_at" => "darwin:1794000000:1000000"))
    refute ready?(process: @identity.merge("started_at" => "darwin:0:123456"))
  end

  def test_freshness_uses_budget_limited_observation_cadence
    config = @branch.last.fetch("data").fetch("config")
    config["intervalSeconds"] = 10
    config["maxObservationsPerHour"] = 1
    assert ready?(now_ms: 19_000 + 3_600_000 + 60_000)
    refute ready?(now_ms: 19_000 + 3_600_000 + 60_001)
    config["maxObservationsPerHour"] = 0
    refute ready?
  end

  def test_freshness_rounds_up_to_the_next_timer_tick
    config = @branch.last.fetch("data").fetch("config")
    config["intervalSeconds"] = 20
    config["timeoutMs"] = 100
    assert ready?(now_ms: 19_000 + 40_100)
    refute ready?(now_ms: 19_000 + 40_101)
  end

  def test_real_sdk_can_bind_after_the_first_prompt
    binding = @branch.shift
    @branch.insert(1, binding)
    assert ready?
  end

  def test_rejects_an_old_process_stale_observation_or_wrong_project
    refute ready?(process: @identity.merge("started_at" => "linux:01234567-89ab-cdef-0123-456789abcdef:99999"))
    refute ready?(now_ms: 110_000)
    refute ready?(root: "/lab/other")
    refute ready?(process: {})
  end

  def test_rejects_missing_or_degraded_required_sources_and_breakers
    evidence = @branch.last.fetch("data").fetch("observerEvidence")
    evidence["sources"].delete("hitl")
    refute ready?
    evidence["sources"]["hitl"] = "degraded"
    refute ready?
    evidence["sources"]["hitl"] = "ok"
    @branch.last.fetch("data")["breaker"] = {"reason" => "quota"}
    refute ready?
  end

  def test_a_restarted_process_must_observe_again_but_need_not_repeat_the_prompt
    new_identity = @identity.merge("started_at" => "linux:01234567-89ab-cdef-0123-456789abcdef:99999")
    @branch << {"type" => "message", "message" => {"role" => "user", "content" => "later work"}}
    @branch << {"type" => "custom", "customType" => "ace-wake-eyes-binding", "data" => {
      "ownerCwd" => "/lab/ace", "process" => {"pid" => 123, "startedAt" => new_identity["started_at"]}}}
    refute ready?(process: new_identity)
    new_snapshot = Marshal.load(Marshal.dump(@branch[4]))
    new_snapshot.fetch("data").fetch("observerEvidence")["process"]["startedAt"] = new_identity["started_at"]
    @branch << new_snapshot
    assert ready?(process: new_identity)
  end

  def test_a_user_turn_before_initial_eyes_evidence_is_not_initialization_proof
    @branch.insert(-2, {"type" => "message", "message" => {"role" => "user", "content" => "other"}})
    refute ready?
  end

  def test_requires_the_prompt_and_an_assistant_response_in_this_branch
    refute ready?(@branch.drop(1))
    @branch[2]["message"]["stopReason"] = "error"
    refute ready?
    @branch[2]["message"]["stopReason"] = "toolUse"
    @branch[3]["message"]["stopReason"] = "error"
    refute ready?
  end

  def test_an_intervening_user_turn_requires_a_later_completed_turn_and_current_binding_snapshot
    @branch.insert(2, {"type" => "message", "message" => {"role" => "user", "content" => "other"}})
    assert ready?
  end

  def test_a_wake_injected_before_the_first_assistant_completion_still_passes_with_recovery
    # Task 8yf.t.fg3 reproduction: a queued wake lands before the first
    # assistant stop (single later completion); healthy snapshots follow.
    wake = {"type" => "message", "message" => {"role" => "user", "content" => "[ace-eyes] Pending revisions"}}
    @branch.insert(2, wake)
    @branch << Marshal.load(Marshal.dump(@branch.last))
    @branch << Marshal.load(Marshal.dump(@branch.last))
    assert ready?
  end

  def test_a_wake_before_the_first_completion_refuses_without_a_later_completed_turn
    wake = {"type" => "message", "message" => {"role" => "user", "content" => "[ace-eyes] Pending revisions"}}
    @branch.insert(2, wake)
    @branch.delete_at(3)
    @branch.delete_at(3)
    refute ready?
    # An assistant error after the wake also stays fail-closed.
    @branch.insert(3, {"type" => "message", "message" => {"role" => "assistant", "stopReason" => "error"}})
    @branch << Marshal.load(Marshal.dump(@branch.last))
    refute ready?
  end

  def test_an_eyes_wake_after_initialization_does_not_invalidate_readiness
    @branch << {"type" => "message", "message" => {"role" => "user", "content" => "[ace-eyes] Pending revisions"}}
    @branch << Marshal.load(Marshal.dump(@branch[4]))
    assert ready?
  end

  # Task 8yp.t.isu: binding-only adapters persist no eyes rows. The trailing
  # entry is then the wake owner's live checkpoint, read while the session's
  # latest turn is still open (a later commission, then the tool call that
  # runs work-on). Its observation precedes the commission: `ace_eyes status`
  # and work-on never acquire a fresh one.
  def active_turn
    @branch.insert(4, {"type" => "message", "timestamp" => "1970-01-01T00:00:19.500Z",
      "message" => {"role" => "user", "content" => "delegate the task"}})
    @branch.insert(5, {"type" => "message", "message" => {"role" => "assistant", "stopReason" => "toolUse"}})
  end

  def test_checkpoint_entry_proves_readiness_during_an_active_turn
    active_turn
    assert ready?(checkpoint_entry: true)
    # The same shape as a persisted row keeps the completed-turn rule.
    refute ready?
  end

  def test_checkpoint_entry_freshness_is_the_ordinary_window
    active_turn
    assert ready?(checkpoint_entry: true, now_ms: 19_000 + 30_000 + 60_000)
    refute ready?(checkpoint_entry: true, now_ms: 19_000 + 30_000 + 60_001)
  end

  def test_checkpoint_entry_requires_a_completed_turn_after_the_binding
    base = Marshal.load(Marshal.dump(@branch))
    active_turn
    @branch.delete_at(3)
    refute ready?(checkpoint_entry: true)
    @branch = Marshal.load(Marshal.dump(base))
    @branch.delete_at(3)
    @branch.delete_at(3)
    @branch.insert(2, {"type" => "message", "message" => {"role" => "user", "content" => "[ace-eyes] Pending revisions"}})
    refute ready?(checkpoint_entry: true)
    # A completed turn that preceded the current binding proves nothing.
    @branch = Marshal.load(Marshal.dump(base))
    binding, _, entry = @branch.values_at(0, 1, 4)
    turn = @branch[2, 2]
    later = [{"type" => "message", "message" => {"role" => "user", "content" => "delegate the task"}},
      {"type" => "message", "message" => {"role" => "assistant", "stopReason" => "toolUse"}}]
    @branch = [@branch[1]] + turn + [binding] + later + [entry]
    refute ready?(checkpoint_entry: true)
    @branch.insert(4, *turn)
    assert ready?(checkpoint_entry: true)
  end

  def test_checkpoint_entry_refuses_an_assistant_error
    active_turn
    @branch.insert(5, {"type" => "message", "message" => {"role" => "assistant", "stopReason" => "error"}})
    refute ready?(checkpoint_entry: true)
    @branch.delete_at(5)
    @branch[3]["message"]["stopReason"] = "error"
    refute ready?(checkpoint_entry: true)
    @branch[3]["message"]["stopReason"] = "aborted"
    refute ready?(checkpoint_entry: true)
  end

  def test_checkpoint_entry_refuses_degraded_foreign_or_broken_evidence
    active_turn
    evidence = @branch.last.fetch("data").fetch("observerEvidence")
    evidence["sources"]["hitl"] = "degraded"
    refute ready?(checkpoint_entry: true)
    evidence["sources"].delete("hitl")
    refute ready?(checkpoint_entry: true)
    evidence["sources"]["hitl"] = "ok"
    @branch.last.fetch("data")["breaker"] = {"reason" => "quota"}
    refute ready?(checkpoint_entry: true)
    @branch.last.fetch("data")["breaker"] = nil
    refute ready?(checkpoint_entry: true, process: @identity.merge("started_at" => "linux:01234567-89ab-cdef-0123-456789abcdef:99999"))
    refute ready?(checkpoint_entry: true, root: "/lab/other")
  end

  def test_persisted_rows_keep_the_completed_turn_rule_beside_a_checkpoint
    active_turn
    persisted = Marshal.load(Marshal.dump(@branch.last))
    @branch.insert(4, persisted)
    assert ready?(checkpoint_entry: true)
    assert ready?
    persisted.fetch("data").fetch("observerEvidence")["sources"]["hitl"] = "degraded"
    assert ready?(checkpoint_entry: true)
    # Legacy: a later healthy row after the user turn still needs a completed turn.
    refute ready?
  end
end
