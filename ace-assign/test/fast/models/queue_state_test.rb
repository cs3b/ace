# frozen_string_literal: true

require_relative "../../test_helper"

class QueueStateTest < AceAssignTestCase
  def setup
    @assignment = Ace::Assign::Models::Assignment.new(
      id: "abc123",
      name: "test",
      created_at: Time.now,
      source_config: "job.yaml"
    )
  end

  def make_step(number:, name:, status:, **attrs)
    Ace::Assign::Models::Step.new(
      number: number,
      name: name,
      status: status,
      instructions: "Test",
      **attrs
    )
  end

  def make_step_with_started_at(number:, name:, status:, started_at:, **attrs)
    Ace::Assign::Models::Step.new(
      number: number,
      name: name,
      status: status,
      instructions: "Test",
      started_at: started_at,
      **attrs
    )
  end

  def test_current_finds_active_step
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :active),
      make_step(number: "030", name: "third", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal "020", state.current.number
  end

  def test_current_nil_when_none_active
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_nil state.current
  end

  def test_active_steps_returns_all_active_steps
    steps = [
      make_step(number: "010", name: "first", status: :active),
      make_step(number: "020", name: "second", status: :active),
      make_step(number: "030", name: "third", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal %w[010 020], state.active_steps.map(&:number)
    assert_equal "010", state.current.number
  end

  def test_pending_filters_correctly
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :pending),
      make_step(number: "030", name: "third", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal 2, state.pending.size
    assert_equal "020", state.pending.first.number
  end

  def test_done_filters_correctly
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :done),
      make_step(number: "030", name: "third", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal 2, state.done.size
  end

  def test_failed_filters_correctly
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :failed)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal 1, state.failed.size
    assert_equal "020", state.failed.first.number
  end

  def test_complete_when_all_done_or_failed
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "030", name: "third", status: :done)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert state.complete?
  end

  def test_not_complete_when_pending
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    refute state.complete?
  end

  def test_find_by_number
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "040", name: "fourth", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal "040", state.find_by_number("040").number
    assert_equal "040", state.find_by_number("40").number
    assert_equal "040", state.find_by_number(40).number
  end

  def test_summary
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :active),
      make_step(number: "030", name: "third", status: :pending),
      make_step(number: "040", name: "fourth", status: :failed)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)
    summary = state.summary

    assert_equal 4, summary[:total]
    assert_equal 1, summary[:done]
    assert_equal 1, summary[:active]
    assert_equal 1, summary[:pending]
    assert_equal 1, summary[:failed]
  end

  # === Hierarchical Tests ===

  def test_children_of_returns_direct_children
    steps = [
      make_step(number: "010", name: "parent", status: :done),
      make_step(number: "010.01", name: "child1", status: :done),
      make_step(number: "010.02", name: "child2", status: :pending),
      make_step(number: "010.01.01", name: "grandchild", status: :pending),
      make_step(number: "020", name: "sibling", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    children = state.children_of("010")
    assert_equal 2, children.size
    numbers = children.map(&:number).sort
    assert_equal ["010.01", "010.02"], numbers
  end

  def test_children_of_returns_empty_for_leaf
    steps = [
      make_step(number: "010", name: "parent", status: :done),
      make_step(number: "010.01", name: "child", status: :done)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    children = state.children_of("010.01")
    assert_equal 0, children.size
  end

  def test_descendants_of_returns_all_nested
    steps = [
      make_step(number: "010", name: "parent", status: :done),
      make_step(number: "010.01", name: "child1", status: :done),
      make_step(number: "010.02", name: "child2", status: :pending),
      make_step(number: "010.01.01", name: "grandchild", status: :pending),
      make_step(number: "020", name: "sibling", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    descendants = state.descendants_of("010")
    assert_equal 3, descendants.size
    numbers = descendants.map(&:number).sort
    assert_equal ["010.01", "010.01.01", "010.02"], numbers
  end

  def test_has_incomplete_children_true
    steps = [
      make_step(number: "010", name: "parent", status: :done),
      make_step(number: "010.01", name: "child1", status: :done),
      make_step(number: "010.02", name: "child2", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert state.has_incomplete_children?("010")
  end

  def test_has_incomplete_children_false
    steps = [
      make_step(number: "010", name: "parent", status: :pending),
      make_step(number: "010.01", name: "child1", status: :done),
      make_step(number: "010.02", name: "child2", status: :done)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    refute state.has_incomplete_children?("010")
  end

  def test_has_incomplete_children_false_no_children
    steps = [
      make_step(number: "010", name: "leaf", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    refute state.has_incomplete_children?("010")
  end

  def test_top_level_returns_root_steps
    steps = [
      make_step(number: "010", name: "parent1", status: :done),
      make_step(number: "010.01", name: "child", status: :pending),
      make_step(number: "020", name: "parent2", status: :pending),
      make_step(number: "030", name: "parent3", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    top = state.top_level
    assert_equal 3, top.size
    numbers = top.map(&:number).sort
    assert_equal ["010", "020", "030"], numbers
  end

  def test_all_numbers
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "010.01", name: "nested", status: :done),
      make_step(number: "020", name: "second", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    numbers = state.all_numbers
    assert_equal ["010", "010.01", "020"], numbers
  end

  def test_hierarchical_structure
    steps = [
      make_step(number: "010", name: "parent", status: :done),
      make_step(number: "010.01", name: "child1", status: :done),
      make_step(number: "010.02", name: "child2", status: :pending),
      make_step(number: "020", name: "leaf", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    hierarchy = state.hierarchical

    # Two top-level entries
    assert_equal 2, hierarchy.size

    # First has children
    first = hierarchy[0]
    assert_equal "010", first[:step].number
    assert_equal 2, first[:children].size

    # Second is a leaf
    second = hierarchy[1]
    assert_equal "020", second[:step].number
    assert_equal 0, second[:children].size
  end

  def test_next_workable_returns_pending_without_incomplete_children
    steps = [
      make_step(number: "010", name: "parent", status: :pending),
      make_step(number: "010.01", name: "child", status: :pending),
      make_step(number: "020", name: "leaf", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    # 010 has an incomplete child (010.01), so should skip to 010.01 or 020
    # Since 010.01 is pending and has no children, it should be workable
    workable = state.next_workable
    # Could be either 010.01 or 020, depending on order
    assert_includes ["010.01", "020"], workable.number
  end

  def test_next_workable_prefers_marked_batch_parent_globally
    steps = [
      make_step(number: "010", name: "batch-tasks", status: :pending, batch_parent: true, parallel: false, fork_retry_limit: 1),
      make_step(number: "010.01", name: "work-on-task", status: :pending, context: "fork"),
      make_step(number: "020", name: "finalize", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal "010", state.next_workable.number
  end

  def test_next_workable_in_subtree_keeps_batch_parent_children_first
    steps = [
      make_step(number: "010", name: "batch-tasks", status: :pending, batch_parent: true, parallel: false, fork_retry_limit: 1),
      make_step(number: "010.01", name: "work-on-task", status: :pending, context: "fork"),
      make_step(number: "020", name: "finalize", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal "010.01", state.next_workable_in_subtree("010").number
  end

  def test_in_subtree_matches_root_and_descendants
    steps = [
      make_step(number: "010", name: "root", status: :pending),
      make_step(number: "010.01", name: "child", status: :pending),
      make_step(number: "020", name: "other", status: :pending)
    ]
    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert state.in_subtree?("010", "010")
    assert state.in_subtree?("010", "010.01")
    refute state.in_subtree?("010", "020")
  end

  def test_subtree_helpers
    steps = [
      make_step(number: "010", name: "root", status: :done),
      make_step(number: "010.01", name: "child1", status: :pending),
      make_step(number: "010.02", name: "child2", status: :failed),
      make_step(number: "020", name: "other", status: :pending)
    ]
    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    subtree = state.subtree_steps("010")
    assert_equal ["010", "010.01", "010.02"], subtree.map(&:number)
    assert state.subtree_failed?("010")
    refute state.subtree_complete?("010")
  end

  def test_next_workable_in_subtree
    steps = [
      make_step(number: "010", name: "root", status: :pending),
      make_step(number: "010.01", name: "child", status: :pending),
      make_step(number: "020", name: "other", status: :pending)
    ]
    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    # root has incomplete children, so first workable in subtree should be child
    workable = state.next_workable_in_subtree("010")
    assert_equal "010.01", workable.number
  end

  def test_next_workable_globally_prefers_pending_fork_root_over_child_descendants
    steps = [
      make_step(number: "010", name: "precheck", status: :done),
      Ace::Assign::Models::Step.new(number: "020", name: "review-cycle", status: :pending, instructions: "x", context: "fork"),
      make_step(number: "020.01", name: "review-pr", status: :pending),
      make_step(number: "030", name: "postcheck", status: :pending)
    ]
    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    workable = state.next_workable
    assert_equal "020", workable.number
  end

  def test_active_in_subtree_filters_to_subtree
    steps = [
      make_step(number: "010", name: "root", status: :pending),
      make_step(number: "010.01", name: "child-a", status: :active),
      make_step(number: "010.02", name: "child-b", status: :active),
      make_step(number: "020", name: "other", status: :active)
    ]
    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal %w[010.01 010.02], state.active_in_subtree("010").map(&:number)
    assert_equal "010.01", state.current_in_subtree("010").number
  end

  def test_nearest_fork_ancestor
    steps = [
      Ace::Assign::Models::Step.new(number: "010", name: "root", status: :pending, instructions: "x", context: "fork"),
      make_step(number: "010.01", name: "child", status: :pending),
      make_step(number: "010.01.01", name: "leaf", status: :pending)
    ]
    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    nearest = state.nearest_fork_ancestor("010.01.01")
    assert_equal "010", nearest.number
  end

  # === Assignment State Tests ===

  def test_assignment_state_empty
    state = Ace::Assign::Models::QueueState.new(steps: [], assignment: @assignment)

    assert_equal :empty, state.assignment_state
  end

  def test_assignment_state_running_with_recent_activity
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step_with_started_at(number: "020", name: "second", status: :active, started_at: Time.now - 60),
      make_step(number: "030", name: "third", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal :running, state.assignment_state
  end

  def test_assignment_state_paused
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :pending),
      make_step(number: "030", name: "third", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal :paused, state.assignment_state
  end

  def test_assignment_state_completed
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :done)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal :completed, state.assignment_state
  end

  def test_assignment_state_failed_when_not_all_complete
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "030", name: "third", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal :failed, state.assignment_state
  end

  def test_assignment_state_failed_when_all_steps_terminal
    # Regression (8yf.t.3ew, completed-aggregate skip): a terminal
    # aggregate with failures is an unsuccessful terminal state, never a
    # completed assignment — failures are not summarized away.
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "030", name: "third", status: :done)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal :failed, state.assignment_state
  end

  def test_assignment_state_failed_with_pending_linked_retry
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "040", name: "second-retry", status: :pending, added_by: "retry_of:020")
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal :failed, state.assignment_state
  end

  def test_assignment_state_stalled
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step_with_started_at(number: "020", name: "second", status: :active, started_at: Time.now - 7200),
      make_step(number: "030", name: "third", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal :stalled, state.assignment_state
  end

  def test_assignment_state_stalled_when_no_started_at
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :active),
      make_step(number: "030", name: "third", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal :stalled, state.assignment_state
  end

  def test_assignment_state_failed_takes_priority_over_running
    # Failed + active but NOT all complete → :failed (not :running)
    steps = [
      make_step(number: "010", name: "first", status: :failed),
      make_step_with_started_at(number: "020", name: "second", status: :active, started_at: Time.now - 60)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal :failed, state.assignment_state
  end

  # === Managed recovery eligibility tests ===

  def test_pending_linked_retries_selects_only_retries_of_failed_steps
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "030", name: "third", status: :done),
      make_step(number: "040", name: "second-retry", status: :pending, added_by: "retry_of:020"),
      make_step(number: "050", name: "first-retry", status: :pending, added_by: "retry_of:010")
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal ["040"], state.pending_linked_retries.map(&:number)
  end

  def test_recovery_eligible_when_pending_linked_retry_exists
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "040", name: "second-retry", status: :pending, added_by: "retry_of:020")
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert state.recovery_eligible?
  end

  def test_recovery_eligible_with_multiple_pending_linked_retries
    steps = [
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "030", name: "third", status: :failed),
      make_step(number: "040", name: "second-retry", status: :pending, added_by: "retry_of:020"),
      make_step(number: "050", name: "third-retry", status: :pending, added_by: "retry_of:030")
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert state.recovery_eligible?
  end

  def test_recovery_ineligible_without_pending_retry
    # The unsuccessful terminal aggregate itself is not recovery-eligible:
    # recovery needs the owner's explicit linked retry on the assignment.
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "030", name: "third", status: :done)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    refute state.recovery_eligible?
  end

  def test_recovery_ineligible_without_failures
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    refute state.recovery_eligible?
  end

  def test_recovery_eligible_with_downstream_pending_work_after_retry
    # Commissioned regression (8yf.t.xnx): a failed leg with its pending
    # linked retry and a legitimate downstream normal pending step (e.g.
    # a publish-approval gate) must stay recovery-eligible — downstream
    # steps are gated behind the retried work, they do not defeat it.
    steps = [
      make_step(number: "010", name: "review", status: :failed),
      make_step(number: "011", name: "review-notes", status: :done),
      make_step(number: "012", name: "review-retry", status: :pending, added_by: "retry_of:010"),
      make_step(number: "020", name: "publish-approval", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert state.recovery_eligible?
  end

  def test_recovery_eligible_with_multiple_retries_and_downstream_pending_work
    steps = [
      make_step(number: "010", name: "review", status: :failed),
      make_step(number: "011", name: "verify", status: :failed),
      make_step(number: "012", name: "review-retry", status: :pending, added_by: "retry_of:010"),
      make_step(number: "013", name: "verify-retry", status: :pending, added_by: "retry_of:011"),
      make_step(number: "020", name: "publish-approval", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert state.recovery_eligible?
  end

  def test_recovery_eligible_with_nested_pending_step_below_retry
    # A pending dotted child below the pending retry sorts strictly after
    # it in step-sequence order — still downstream, still eligible.
    steps = [
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "040", name: "second-retry", status: :pending, added_by: "retry_of:020"),
      make_step(number: "040.01", name: "retry-child", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert state.recovery_eligible?
  end

  def test_recovery_ineligible_with_pending_work_before_retry
    # Commissioned boundary (8yf.t.xnx): pending normal work sorting
    # before the retry point means the queue is not simply "failed step
    # retried, downstream waiting" and defeats eligibility.
    steps = [
      make_step(number: "010", name: "unrelated", status: :pending),
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "040", name: "second-retry", status: :pending, added_by: "retry_of:020")
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal "010", state.next_workable.number
    refute state.recovery_eligible?
  end

  def test_retry_chain_precedes_work_gated_by_the_original_failure
    steps = [
      make_step(number: "010", name: "build", status: :failed),
      make_step(number: "011", name: "dependent", status: :pending),
      make_step(number: "012", name: "build", status: :failed, added_by: "retry_of:010"),
      make_step(number: "013", name: "build", status: :pending, added_by: "retry_of:012")
    ]
    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)
    assert_equal "013", state.next_workable.number
  end

  def test_recovery_ineligible_when_any_pending_work_precedes_retry
    # Any single pending non-retry step at or before the first pending
    # linked retry defeats eligibility, even when downstream work exists.
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "015", name: "unrelated", status: :pending),
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "040", name: "second-retry", status: :pending, added_by: "retry_of:020"),
      make_step(number: "050", name: "publish-approval", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    refute state.recovery_eligible?
  end

  def test_recovery_ineligible_with_unpadded_pending_step_before_retry
    # Mixed-padding regression (review finding 8yfyb7am): verbatim job.yaml
    # numbers pass through unpadded, so ordering must use the canonical
    # StepSorter numeric order — "10" sorts BEFORE the "040" retry (raw
    # String comparison would wrongly classify it as downstream).
    steps = [
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "040", name: "second-retry", status: :pending, added_by: "retry_of:020"),
      make_step(number: "10", name: "verbatim-unpadded", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    refute state.recovery_eligible?
  end

  def test_recovery_eligible_with_unpadded_pending_step_after_retry
    # Unpadded pending work that sorts after the retry point in canonical
    # step-sequence order stays downstream and keeps eligibility.
    steps = [
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "040", name: "second-retry", status: :pending, added_by: "retry_of:020"),
      make_step(number: "45", name: "verbatim-unpadded", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert state.recovery_eligible?
  end

  def test_recovery_ineligible_with_unlinked_pending_retry_before_retry
    # Boundary (review round 2): pending work that is not a LINKED retry —
    # here an unlinked retry of a done step — sorting before the first
    # pending linked retry defeats eligibility (fail-closed: the queue is
    # not simply "failed step retried, downstream waiting").
    steps = [
      make_step(number: "010", name: "done-step", status: :done),
      make_step(number: "020", name: "failed-step", status: :failed),
      make_step(number: "025", name: "unlinked-retry", status: :pending, added_by: "retry_of:010"),
      make_step(number: "040", name: "linked-retry", status: :pending, added_by: "retry_of:020")
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    refute state.recovery_eligible?
  end

  def test_recovery_eligible_with_unlinked_pending_retry_after_retry
    # Positive control for the unlinked-retry boundary: an unlinked retry
    # of a done step sorting strictly after the first pending linked retry
    # is downstream work and does not defeat eligibility.
    steps = [
      make_step(number: "010", name: "done-step", status: :done),
      make_step(number: "020", name: "failed-step", status: :failed),
      make_step(number: "040", name: "linked-retry", status: :pending, added_by: "retry_of:020"),
      make_step(number: "050", name: "unlinked-retry", status: :pending, added_by: "retry_of:010")
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert state.recovery_eligible?
  end

  def test_recovery_eligible_with_nil_numbered_pending_step
    # Review finding 8yfzdwqm (z4n REJECT on PR91 head b64b8bb3): an
    # operator-created unnumbered stray step (StepFileParser -> number: nil)
    # crashed recovery_eligible? with NoMethodError in StepSorter.compare.
    # Unorderable steps neither establish nor defeat eligibility, so the
    # commissioned shape (failed step + pending linked retry + gated
    # downstream) stays recovery-eligible.
    steps = [
      make_step(number: "010", name: "review", status: :failed),
      make_step(number: "012", name: "review-retry", status: :pending, added_by: "retry_of:010"),
      make_step(number: "020", name: "publish-approval", status: :pending),
      make_step(number: nil, name: "scratch", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert state.recovery_eligible?
  end

  def test_recovery_stays_ineligible_with_nil_numbered_pending_step
    # A nil-numbered stray never rescues an ineligible queue: pending
    # non-retry work at or before the retry point still defeats eligibility.
    steps = [
      make_step(number: "010", name: "unrelated", status: :pending),
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "040", name: "second-retry", status: :pending, added_by: "retry_of:020"),
      make_step(number: nil, name: "scratch", status: :pending)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    refute state.recovery_eligible?
  end

  def test_recovery_eligible_with_nil_numbered_linked_retry_claim
    # An unnumbered stray claiming retry_of must not crash first-retry
    # selection: the anchor is chosen among numbered linked retries only.
    steps = [
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "040", name: "second-retry", status: :pending, added_by: "retry_of:020"),
      make_step(number: nil, name: "scratch-retry", status: :pending, added_by: "retry_of:020")
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert state.recovery_eligible?
  end

  def test_recovery_ineligible_with_pending_retry_of_done_step
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "040", name: "first-retry", status: :pending, added_by: "retry_of:010")
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    refute state.recovery_eligible?
  end

  def test_recovery_ineligible_while_step_active
    steps = [
      make_step(number: "020", name: "second", status: :failed),
      make_step_with_started_at(number: "040", name: "second-retry", status: :active,
        started_at: Time.now - 60, added_by: "retry_of:020")
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    refute state.recovery_eligible?
  end

  # === Recovered-success aggregate tests (8yf.t.3ew review fix) ===

  def test_assignment_state_completed_after_done_linked_retry
    # The lifecycle exit for a recovered leg: the failed original keeps
    # its failed row, but the aggregate truthfully reports completed
    # because the failed work has a done linked retry.
    now = Time.now
    steps = [
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "020", name: "second", status: :failed, completed_at: now),
      make_step(number: "021", name: "second", status: :done, added_by: "retry_of:020", started_at: now, report: "Verified")
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal :completed, state.assignment_state
    assert state.recovered?
    assert_equal :failed, state.steps.find { |s| s.number == "020" }.status
  end

  def test_verified_chain_requires_intact_history_even_with_equal_timestamps
    now = Time.now
    attrs = {name: "build", completed_at: now, started_at: now}
    second = make_step(**attrs, number: "021", status: :failed, added_by: "retry_of:020")
    final = make_step(**attrs, number: "022", status: :done, added_by: "retry_of:021", report: "Verified")
    [nil, "retry_of:021", "retry_of:099"].each do |link|
      first = make_step(**attrs, number: "020", status: :failed, added_by: link)
      state = Ace::Assign::Models::QueueState.new(steps: [first, second, final], assignment: @assignment)
      if link
        assert_equal :failed, state.assignment_state
        assert_equal [first, second], state.unresolved_failures
        refute state.recovered?
      else
        assert_equal :completed, state.assignment_state
        assert state.recovered?
        assert state.recovered_failure?(first)
        assert state.recovered_failure?(second)
      end
    end
  end

  def test_unverified_retry_does_not_resolve_an_earlier_failure
    now = Time.now
    first = make_step(number: "010", name: "build", status: :failed, completed_at: now)
    attrs = {number: "011", status: :done, name: "build", started_at: now, report: "Verified", added_by: "retry_of:010"}
    [{name: "other"}, {report: nil}, {started_at: now - 1}, {number: "010.01"}].each do |change|
      last = make_step(**attrs.merge(change))
      state = Ace::Assign::Models::QueueState.new(steps: [first, last], assignment: @assignment)
      assert_equal :failed, state.assignment_state
      refute state.recovered?
    end
  end

  def test_interrupted_finish_blocks_launch_and_resume_until_verified
    parent = make_step(number: "010", name: "parent", status: :pending)
    child = make_step(number: "010.01", name: "child", status: :done, report: "Done")
    active = make_step(number: "020", name: "work", status: :active, started_at: Time.now, report: "Done")
    [[parent, child], [active]].each do |steps|
      state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)
      assert_equal :stalled, state.assignment_state
      assert_nil state.next_workable
      refute state.recovery_eligible?
    end
  end

  def test_interrupted_or_unreadable_queue_blocks_managed_recovery
    first = make_step(number: "010", name: "build", status: :failed)
    attrs = {number: "011", name: "build", status: :pending, added_by: "retry_of:010"}
    pending = make_step(**attrs)
    interrupted = make_step(**attrs, report: "Unconfirmed")
    state = Ace::Assign::Models::QueueState.new(steps: [first, interrupted], assignment: @assignment)
    refute state.recovery_eligible?
    assert_nil state.next_workable
    state = Ace::Assign::Models::QueueState.new(steps: [first, pending], assignment: @assignment, read_error: "unreadable")
    refute state.recovery_eligible?
    assert_equal :stalled, state.assignment_state
    assert_nil state.next_workable
  end

  def test_assignment_state_failed_when_retry_failed_again
    steps = [
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "021", name: "second-retry", status: :failed, added_by: "retry_of:020")
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal :failed, state.assignment_state
    refute state.recovered?
    refute state.recovery_eligible?
  end

  def test_assignment_state_failed_with_partially_recovered_failures
    steps = [
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "021", name: "second-retry", status: :done, added_by: "retry_of:020"),
      make_step(number: "030", name: "third", status: :failed)
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal :failed, state.assignment_state
    refute state.recovered?
  end

  def test_recovery_ineligible_for_recovered_aggregate
    # A recovered leg is finished; no further recovery launch may be
    # selected against it.
    steps = [
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "021", name: "second-retry", status: :done, added_by: "retry_of:020")
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    refute state.recovery_eligible?
  end

  def test_recovered_failure_requires_retry_of_that_failed_step
    steps = [
      make_step(number: "020", name: "second", status: :failed),
      make_step(number: "010", name: "first", status: :done),
      make_step(number: "011", name: "first-retry", status: :done, added_by: "retry_of:010")
    ]

    state = Ace::Assign::Models::QueueState.new(steps: steps, assignment: @assignment)

    assert_equal :failed, state.assignment_state
    refute state.recovered?
  end
end
