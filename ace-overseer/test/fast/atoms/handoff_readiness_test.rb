# frozen_string_literal: true

require_relative "../../test_helper"

class HandoffReadinessTest < AceOverseerTestCase
  def leg(role, assignment, state, start_config: role && ".ace-local/coworker/prepare/#{role}.yml")
    {"role" => role, "assignment" => assignment, "name" => "#{assignment}", "state" => state,
     "start_config" => start_config}
  end

  def test_finished_predecessor_unlocks_next_leg
    legs = [
      leg("worker", "w1", "completed"),
      leg("reviewer", "r1", "paused"),
      leg("integrator", "i1", "paused")
    ]

    result = Ace::Overseer::Atoms::HandoffReadiness.evaluate(legs: legs)

    assert_equal :ready, result[:status]
    assert_equal "reviewer", result[:next]["role"]
    assert_equal "r1", result[:next]["assignment"]
  end

  def test_all_legs_completed_means_sequence_complete
    # Review fix (8yf.t.3ew, 8yf7y9ld): sequence-complete precedes the
    # active-executor gate — nothing is left to start, so a fully
    # completed sequence reports complete even while the last leg's
    # executor still holds the worktree (process-reports retires it).
    legs = [leg("worker", "w1", "completed"), leg("reviewer", "r1", "completed")]
    active = {active: true, evidence: {"assignment" => "r1", "state" => "running", "source" => "config"}}

    result = Ace::Overseer::Atoms::HandoffReadiness.evaluate(legs: legs, active_executor: active)

    assert_equal :sequence_complete, result[:status]
  end

  def test_active_executor_refuses_regardless_of_states
    legs = [leg("worker", "w1", "completed"), leg("reviewer", "r1", "paused")]
    active = {active: true, evidence: {"assignment" => "w1", "state" => "running", "source" => "config"}}

    result = Ace::Overseer::Atoms::HandoffReadiness.evaluate(legs: legs, active_executor: active)

    assert_equal :refused, result[:status]
    assert_includes result[:reasons].join("; "), "an executor still holds the worktree"
    assert_includes result[:reasons].join("; "), "w1"
  end

  def test_commission_gate_does_not_shadow_explicit_recovery_selection
    # Review fix (8yf.t.3ew, 8yf7jals): a commissioned failed assignment
    # makes the coarse ActiveExecutorRule report active — the recovery
    # selection on that same leg must stay reachable; the launcher's own
    # receipt guards govern the replacement launch.
    legs = [leg("worker", "w1", "failed").merge("recovery" => true), leg("reviewer", "r1", "paused")]
    active = {active: true, evidence: {"assignment" => "w1", "state" => "failed", "source" => "config"}}

    result = Ace::Overseer::Atoms::HandoffReadiness.evaluate(legs: legs, active_executor: active)

    assert_equal :ready, result[:status]
    assert_equal true, result[:recovery]
    assert_equal "w1", result[:next]["assignment"]
  end

  def test_commission_gate_still_refuses_other_or_live_evidence
    # Evidence on a DIFFERENT assignment refuses even when the next leg
    # is recovery-eligible ...
    legs = [leg("worker", "w1", "failed").merge("recovery" => true), leg("reviewer", "r1", "paused")]
    active = {active: true, evidence: {"assignment" => "r1", "state" => "running", "source" => "config"}}
    result = Ace::Overseer::Atoms::HandoffReadiness.evaluate(legs: legs, active_executor: active)
    assert_equal :refused, result[:status]

    # ... and a failed leg WITHOUT a recorded retry is never exempt.
    active = {active: true, evidence: {"assignment" => "w1", "state" => "failed", "source" => "config"}}
    result = Ace::Overseer::Atoms::HandoffReadiness.evaluate(
      legs: [leg("worker", "w1", "failed"), leg("reviewer", "r1", "paused")], active_executor: active)
    assert_equal :refused, result[:status]
  end

  def test_predecessor_not_terminal_refuses_instead_of_handing_off
    legs = [
      leg("worker", "w1", "running"),
      leg("reviewer", "r1", "paused")
    ]

    result = Ace::Overseer::Atoms::HandoffReadiness.evaluate(legs: legs)

    assert_equal :refused, result[:status]
    assert_includes result[:reasons].join("; "), "assignment w1"
    assert_includes result[:reasons].join("; "), "state running"
  end

  def test_failed_predecessor_is_not_a_finished_leg
    legs = [
      leg("worker", "w1", "failed"),
      leg("reviewer", "r1", "paused")
    ]

    result = Ace::Overseer::Atoms::HandoffReadiness.evaluate(legs: legs)

    assert_equal :refused, result[:status]
    assert_includes result[:reasons].join("; "), "failed"
  end

  def test_failed_leg_with_pending_linked_retry_is_explicit_recovery_selection
    # Regression (8yf.t.3ew, retry-refusal): an honestly-failed leg whose
    # blocker was resolved carries a pending linked retry on the SAME
    # assignment; the gate selects it as an explicit recovery instead of
    # refusing the sequence or silently skipping to the next role.
    legs = [
      leg("worker", "w1", "failed").merge("recovery" => true),
      leg("reviewer", "r1", "paused")
    ]

    result = Ace::Overseer::Atoms::HandoffReadiness.evaluate(legs: legs)

    assert_equal :ready, result[:status]
    assert_equal true, result[:recovery]
    assert_equal "worker", result[:next]["role"]
    assert_equal "w1", result[:next]["assignment"]
  end

  def test_failed_leg_without_recorded_retry_stays_refused
    # The caller cannot force recovery: the probe-carried eligibility
    # (state failed + pending linked retry recorded by the owner) is
    # required, otherwise the leg keeps the investigation refusal.
    legs = [
      leg("worker", "w1", "failed").merge("recovery" => false),
      leg("reviewer", "r1", "paused")
    ]

    result = Ace::Overseer::Atoms::HandoffReadiness.evaluate(legs: legs)

    assert_equal :refused, result[:status]
    assert_includes result[:reasons].join("; "),
      "state failed - not startable; investigate or resume, never start a second executor"
  end

  def test_ordinary_leg_start_reports_no_recovery
    legs = [leg("worker", "w1", "completed"), leg("reviewer", "r1", "paused")]

    result = Ace::Overseer::Atoms::HandoffReadiness.evaluate(legs: legs)

    assert_equal :ready, result[:status]
    assert_equal false, result[:recovery]
  end

  def test_unknown_state_is_not_a_free_resource
    legs = [
      leg("worker", "w1", ""),
      leg("reviewer", "r1", "paused")
    ]

    result = Ace::Overseer::Atoms::HandoffReadiness.evaluate(legs: legs)

    assert_equal :refused, result[:status]
    assert_includes result[:reasons].join("; "), "unknown"
  end

  def test_stalled_next_leg_refuses_too
    legs = [leg("worker", "w1", "completed"), leg("reviewer", "r1", "stalled")]

    result = Ace::Overseer::Atoms::HandoffReadiness.evaluate(legs: legs)

    assert_equal :refused, result[:status]
    assert_includes result[:reasons].join("; "), "stalled"
    assert_includes result[:reasons].join("; "), "never start a second executor"
  end

  def test_next_leg_without_start_config_refuses
    legs = [leg("worker", "w1", "completed"), leg(nil, "r1", "paused")]

    result = Ace::Overseer::Atoms::HandoffReadiness.evaluate(legs: legs)

    assert_equal :refused, result[:status]
    assert_includes result[:reasons].join("; "), "no usable start config"
  end

  def test_next_leg_with_blank_role_refuses_like_missing_config
    legs = [leg("worker", "w1", "completed"), leg("", "r1", "paused", start_config: nil)]

    result = Ace::Overseer::Atoms::HandoffReadiness.evaluate(legs: legs)

    assert_equal :refused, result[:status]
    assert_includes result[:reasons].join("; "), "no usable start config"
  end

  def test_empty_sequence_refuses
    result = Ace::Overseer::Atoms::HandoffReadiness.evaluate(legs: [])

    assert_equal :refused, result[:status]
    assert_includes result[:reasons].join("; "), "no role-sequence assignments"
  end
end
