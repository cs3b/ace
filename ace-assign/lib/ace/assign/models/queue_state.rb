# frozen_string_literal: true

module Ace
  module Assign
    module Models
      # Queue state model representing a snapshot of the work queue.
      #
      # Pure data carrier with no business logic (ATOM pattern).
      # Provides convenient accessors for queue analysis.
      #
      # @example
      #   state = QueueState.new(steps: steps, assignment: assignment)
      #   state.current  # => Deepest active step
      #   state.pending  # => Array of pending steps
      class QueueState
        attr_reader :steps, :assignment, :read_error

        # @param steps [Array<Step>] All steps in queue order
        # @param assignment [Assignment] Assignment metadata
        def initialize(steps:, assignment:, read_error: nil)
          @read_error = read_error
          @steps = steps.freeze
          @assignment = assignment
          @children_index = build_children_index(steps)
        end

        # Get the deterministic single-step active target.
        #
        # Returns the deepest active step in queue order. When several active
        # branches exist globally, this is an internal convenience only; public
        # status should use active_steps.
        #
        # @return [Step, nil] Deepest active step or nil
        def current
          deepest_active
        end

        # Get all active steps in queue order.
        # @return [Array<Step>] Active steps
        def active_steps
          steps.select { |s| s.status == :active }
        end

        # Get all pending steps
        # @return [Array<Step>] Pending steps
        def pending
          steps.select { |s| s.status == :pending }
        end

        # Get all done steps
        # @return [Array<Step>] Completed steps
        def done
          steps.select { |s| s.status == :done }
        end

        # Get all failed steps
        # @return [Array<Step>] Failed steps
        def failed
          steps.select { |s| s.status == :failed }
        end

        # A failed attempt remains in history. Only a matching, reported
        # retry can resolve it, including earlier failures in the same chain.
        def unresolved_failures
          return @unresolved_failures if @unresolved_failures

          by_number = failed.to_h { |step| [step.number, step] }
          done.each do |attempt|
            next if attempt.report.to_s.strip.empty?

            while (original = by_number[attempt.retry_of])
              break unless original.name == attempt.name && original.instructions == attempt.instructions
              break unless Atoms::StepNumbering.parent_of(original.number) == Atoms::StepNumbering.parent_of(attempt.number)
              break unless original.completed_at && attempt.started_at && attempt.started_at >= original.completed_at

              by_number.delete(original.number)
              attempt = original
            end
          end
          @unresolved_failures = by_number.values.freeze
        end

        # A crash can also leave a parent waiting for its automatic report
        # after the final child has already been published.
        def recovery_steps
          steps.select do |step|
            step.workable? && (step.report || (children_of(step.number).any? && !has_incomplete_children?(step.number)))
          end
        end

        def check_recovery!(scope_root: nil)
          interrupted = recovery_steps.select { |step| !scope_root || in_subtree?(scope_root, step.number) }
          return if interrupted.empty?

          numbers = interrupted.map(&:number).join(", ")
          raise StepErrors::InvalidState,
            "Interrupted completion at #{numbers}. Verify worker and actual effect before repeating the exact finish."
        end

        # Get next pending step
        # @return [Step, nil] Next step to work on
        def next_pending
          pending.first
        end

        # Check if queue is empty
        # @return [Boolean]
        def empty?
          !read_error && steps.empty?
        end

        # Check if all steps are complete (no pending or active)
        # @return [Boolean]
        def complete?
          !read_error && steps.all?(&:complete?)
        end

        # Get step by number
        # @param number [String] Step number (e.g., "010", "040")
        # @return [Step, nil] Found step
        def find_by_number(number)
          # Normalize to string without leading zeros for comparison
          normalized = number.to_s.sub(/^0+/, "")
          steps.find do |s|
            next unless s.number
            s.number.sub(/^0+/, "") == normalized || s.number == number.to_s
          end
        end

        # Get last step in queue
        # @return [Step, nil] Last step
        def last
          steps.last
        end

        # Get last completed step
        # @return [Step, nil] Last done step
        def last_done
          done.last
        end

        # Total step count
        # @return [Integer] Number of steps
        def size
          steps.size
        end

        # Computed assignment state based on step statuses
        #
        # States (checked in priority order):
        # - :empty     - No steps in queue
        # - :completed - Successful completion (all steps done), or a
        #                recovered success: every step terminal and every
        #                failed step has a done linked retry (the failed
        #                rows themselves stay failed for history)
        # - :failed    - Has failed step(s) not recovered by a done linked
        #                retry; failures are never summarized away, not
        #                even when every step has already reached a
        #                terminal status (an unsuccessful terminal state)
        # - :running   - Has active step(s) with recent activity (< 1 hour)
        # - :stalled   - Has active step(s) but all are stale (> 1 hour)
        # - :paused    - Has pending but no active step (interrupted)
        #
        # @return [Symbol] Assignment state
        def assignment_state
          # Only discovery constructs an unreadable snapshot. Keep it
          # in-flight for inventory consumers and ineligible for pruning.
          return :stalled if read_error
          return :empty if empty?
          return :failed if unresolved_failures.any?
          return :completed if complete?
          return :running if active_steps.any? && recently_active?
          return :stalled if active_steps.any?

          :paused
        end

        # Truthful recovered-success verdict (aggregate level only): every
        # step is terminal and every failed step has a done linked retry.
        # The failed step rows keep their failed status — history is
        # preserved; the aggregate reports that the failed work has a
        # done outcome, so a recovered leg can leave the failed state
        # through the normal lifecycle (handoff, outcome, discovery).
        #
        # @return [Boolean]
        def recovered?
          return false unless complete?

          failed.all? { |step| recovered_failure?(step) }
        end

        # Whether the failed step has at least one done linked retry.
        #
        # @param step [Step] failed step
        # @return [Boolean]
        def recovered_failure?(step)
          steps.any? { |other| other.retry? && other.status == :done && other.retry_of == step.number }
        end

        # Pending steps that are linked retries of failed steps.
        #
        # @return [Array<Step>] Pending linked retries in queue order
        def pending_linked_retries
          failed_numbers = failed.map(&:number)
          pending.select { |step| step.retry? && failed_numbers.include?(step.retry_of) }
        end

        # Managed-recovery eligibility (read-only truth for explicit
        # recovery selection by the overseer): the assignment reached an
        # unsuccessful terminal state — failed steps, nothing active —
        # and the owner recorded a pending linked retry of a failed step
        # while every other pending step sorts strictly after the first
        # pending linked retry in step-sequence order (canonical
        # Atoms::StepSorter order — the same order the queue scanner
        # establishes; downstream steps legitimately gated behind the
        # retried work do not defeat recovery). Eligibility never
        # reinterprets the aggregate: the failed history stays failed; the
        # pending linked retry is the owner's explicit re-entry decision.
        # Pending work that is not a linked retry — including an unlinked
        # retry of a done step — sorting at or before the retry point means
        # the queue is not simply "failed step retried, downstream waiting"
        # and defeats eligibility.
        #
        # Unnumbered steps — operator-created stray files whose filenames
        # carry no step number (StepFileParser -> number: nil) — are
        # unorderable in step-sequence terms: they neither establish nor
        # defeat eligibility and never crash the check; the retry boundary
        # is decided among numbered steps only (review finding 8yfzdwqm).
        #
        # @return [Boolean]
        def recovery_eligible?
          return false if failed.empty?
          return false if active_steps.any?

          linked = pending_linked_retries
          return false if linked.empty?

          numbered_linked = linked.select { |step| step.number }
          return false if numbered_linked.empty?

          first_retry = numbered_linked.min_by { |step| Atoms::StepSorter.number_key(step.number) }
          pending.reject { |step| linked.include?(step) }
                 .reject { |step| step.number.nil? }
                 .none? { |step| Atoms::StepSorter.compare(step.number, first_retry.number) <= 0 }
        end

        # Check if any active step has recent activity.
        # @param threshold [Integer] Seconds since started_at to consider active (default: 1 hour)
        # @return [Boolean]
        def recently_active?(threshold: 3600)
          active_steps.any? do |step|
            step.started_at && ((Time.now - step.started_at) < threshold)
          end
        end

        # Summary for display
        # @return [Hash] Summary statistics
        def summary
          return {read_error: read_error} if read_error

          {
            total: size,
            done: done.size,
            active: active_steps.size,
            pending: pending.size,
            failed: failed.size
          }
        end

        # Get deepest active step in queue order.
        #
        # @return [Step, nil] Deepest active step
        def deepest_active
          deepest_active_from(active_steps)
        end

        # Get all direct children of a step (O(1) via index)
        # @param parent_number [String] Parent step number
        # @return [Array<Step>] Direct child steps
        def children_of(parent_number)
          @children_index[parent_number] || []
        end

        # Get all descendants (children, grandchildren, etc.) of a step
        # @param parent_number [String] Parent step number
        # @return [Array<Step>] All descendant steps
        def descendants_of(parent_number)
          steps.select { |s| Atoms::StepNumbering.child_of?(s.number, parent_number) }
        end

        # Check whether a step number belongs to a subtree rooted at root_number.
        #
        # @param root_number [String] Subtree root step number
        # @param step_number [String] Candidate step number
        # @return [Boolean] True when candidate is root or descendant of root
        def in_subtree?(root_number, step_number)
          step_number == root_number || Atoms::StepNumbering.child_of?(step_number, root_number)
        end

        # Get all steps in a subtree (root + descendants), preserving queue order.
        #
        # @param root_number [String] Subtree root step number
        # @return [Array<Step>] Subtree steps in queue order
        def subtree_steps(root_number)
          steps.select { |s| in_subtree?(root_number, s.number) }
        end

        # Check whether all steps in a subtree are complete.
        #
        # @param root_number [String] Subtree root step number
        # @return [Boolean] True when every subtree step is complete
        def subtree_complete?(root_number)
          scoped = subtree_steps(root_number)
          return false if scoped.empty?

          scoped.all?(&:complete?)
        end

        # Check whether a subtree has an unresolved failed attempt.
        #
        # @param root_number [String] Subtree root step number
        # @return [Boolean] True when any subtree step failed
        def subtree_failed?(root_number)
          unresolved_failures.any? { |step| in_subtree?(root_number, step.number) }
        end

        # Get the deterministic active target within a subtree.
        #
        # @param root_number [String] Subtree root step number
        # @return [Step, nil] Deepest active step inside subtree, if any
        def current_in_subtree(root_number)
          deepest_active_in_subtree(root_number)
        end

        # Get all active steps within a subtree.
        #
        # @param root_number [String] Subtree root step number
        # @return [Array<Step>] Active steps inside subtree
        def active_in_subtree(root_number)
          subtree_steps(root_number)
            .select { |s| s.status == :active }
        end

        # Get the deepest active step within a subtree.
        #
        # @param root_number [String] Subtree root step number
        # @return [Step, nil] Deepest active step in subtree
        def deepest_active_in_subtree(root_number)
          deepest_active_from(active_in_subtree(root_number))
        end

        # Get next workable step constrained to a subtree.
        #
        # @param root_number [String] Subtree root step number
        # @return [Step, nil] Next pending workable step inside subtree
        def next_workable_in_subtree(root_number)
          next_workable(scope_root: root_number)
        end

        # Build ancestor chain from closest parent to root.
        #
        # @param number [String] Step number
        # @return [Array<String>] Ancestor numbers, nearest first
        def ancestor_chain(number)
          chain = []
          parent = Atoms::StepNumbering.parent_of(number)
          while parent
            chain << parent
            parent = Atoms::StepNumbering.parent_of(parent)
          end
          chain
        end

        # Find nearest ancestor (or self) that has context: fork.
        #
        # @param number [String] Step number
        # @return [Step, nil] Nearest fork-scoped step
        def nearest_fork_ancestor(number)
          step = find_by_number(number)
          return nil unless step

          return step if step.fork?

          ancestor_chain(number).each do |ancestor_number|
            ancestor = find_by_number(ancestor_number)
            return ancestor if ancestor&.fork?
          end

          nil
        end

        # Check if a step has any incomplete children
        # @param parent_number [String] Parent step number
        # @return [Boolean] True if any child is not done
        def has_incomplete_children?(parent_number)
          children_of(parent_number).any? { |s| s.workable? || unresolved_failures.include?(s) }
        end

        # Get next workable pending step considering hierarchy and active fork ownership.
        # A step is workable if it's pending and has no incomplete children.
        #
        # Pending descendants under an active fork root are hidden unless the caller
        # is explicitly scoped inside that root.
        #
        # @param scope_root [String, nil] Optional subtree scope
        # @return [Step, nil] Next step to work on
        def next_workable(scope_root: nil)
          return nil if recovery_steps.any?

          candidate_steps = scope_root ? subtree_steps(scope_root) : steps
          workable = candidate_steps
            .select { |s| s.status == :pending }
            .reject { |s| has_incomplete_children?(s.number) && !runnable_delegation_parent?(s, scope_root: scope_root) }
            .reject { |s| hidden_by_active_fork_root?(s.number, scope_root: scope_root) }
          workable.find { |step| step.retry? && unresolved_failures.any? { |failure| failure.number == step.retry_of } } || workable.first
        end

        # Get active fork roots in queue order.
        #
        # @return [Array<Step>] Active fork-scoped steps
        def active_fork_roots
          active_steps.select(&:fork?)
        end

        # Check whether active steps inside a subtree fan out across more than one branch.
        #
        # @param root_number [String] Subtree root step number
        # @param extra_active [Array<String>] Additional active step numbers to include
        # @return [Boolean] True when active steps inside the subtree are not on a single path
        def active_branch_conflict_in_subtree?(root_number, extra_active: [])
          active_numbers = active_in_subtree(root_number).map(&:number) + Array(extra_active).map(&:to_s)
          unique_active = active_numbers.uniq
          unique_active.combination(2).any? do |left, right|
            !(in_subtree?(left, right) || in_subtree?(right, left))
          end
        end

        # Get all step numbers as an array
        # @return [Array<String>] All step numbers
        def all_numbers
          steps.map(&:number)
        end

        # Get top-level (root) steps only
        # @return [Array<Step>] Steps with no parent
        def top_level
          steps.select { |s| Atoms::StepNumbering.top_level?(s.number) }
        end

        # Build hierarchical structure for display
        # @return [Array<Hash>] Nested structure with :step and :children keys
        def hierarchical
          build_hierarchy(nil)
        end

        private

        def runnable_delegation_parent?(step, scope_root:)
          return false unless scope_root.nil? || scope_root.to_s.strip.empty?

          step.batch_parent == true || step.fork?
        end

        # Build index of children by parent number for O(1) lookups
        # @param steps [Array<Step>] All steps
        # @return [Hash<String, Array<Step>>] Parent number => children mapping
        def build_children_index(steps)
          index = Hash.new { |h, k| h[k] = [] }
          steps.each do |step|
            parsed = Atoms::StepNumbering.parse(step.number)
            index[parsed[:parent]] << step if parsed[:parent]
          end
          index
        end

        def build_hierarchy(parent_number)
          parent_steps = if parent_number.nil?
            top_level
          else
            children_of(parent_number)
          end

          parent_steps.map do |step|
            {
              step: step,
              children: build_hierarchy(step.number)
            }
          end
        end

        def deepest_active_from(active)
          return nil if active.empty?

          max_depth = active.map { |step| step.number.to_s.split(".").length }.max
          active.find { |step| step.number.to_s.split(".").length == max_depth }
        end

        def hidden_by_active_fork_root?(step_number, scope_root:)
          active_fork_roots.any? do |root|
            next false if step_number == root.number
            next false unless in_subtree?(root.number, step_number)
            next false if scope_root && in_subtree?(root.number, scope_root)

            true
          end
        end
      end
    end
  end
end
