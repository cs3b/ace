# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/test_runner/suite"

module Ace
  module TestRunner
    module Suite
      class OrchestratorTest < Minitest::Test
        def setup
          @packages = [
            {"name" => "ace-support-core", "path" => File.expand_path("../../..", __dir__)}
          ]
        end

        def test_operation_only_suite_counts_reused_operations_separately_from_test_cases
          runner = Orchestrator.new("test_suite" => {"packages" => @packages})
          package = runner.packages.first
          [false, true].each do |reused|
            status = {success: true, completed: true, reused: reused, results: {operations: 1}}
            summary = ResultAggregator.new([package], runtime_results: {package.fetch("entry_id") => status}).aggregate
            summary.merge!(exit_code: 0, target: "full", duration: 1, execution_id: "run-id", peak_workers: 1, worker_limit: 1)
            output, = capture_io { runner.send(:print_compact, summary, "summary.json", [], max_display: 3) }
            assert_includes output, "PASS full 1 operation"
            assert_includes output, reused ? "0 fresh, 1 reused" : "1 fresh, 0 reused"
            refute_match(/0\/0|fresh 0 reused 0/, output)
            assert_equal 1, output.lines.size
            assert_operator output.bytesize, :<=, 1024
            assert_includes output, "Details: summary.json"
            assert_equal [0, 0, 0], summary.values_at(:total_tests, :fresh_tests, :reused_tests)
          end
        end

        def test_create_display_manager_returns_simple_by_default
          config = {
            "test_suite" => {
              "packages" => @packages
            }
          }

          orchestrator = Orchestrator.new(config)
          display_manager = orchestrator.send(:create_display_manager)

          assert_instance_of SimpleDisplayManager, display_manager
        end

        def test_create_display_manager_returns_simple_when_progress_false
          config = {
            "test_suite" => {
              "packages" => @packages,
              "progress" => false
            }
          }

          orchestrator = Orchestrator.new(config)
          display_manager = orchestrator.send(:create_display_manager)

          assert_instance_of SimpleDisplayManager, display_manager
        end

        def test_create_display_manager_returns_animated_when_progress_true
          config = {
            "test_suite" => {
              "packages" => @packages,
              "progress" => true
            }
          }

          orchestrator = Orchestrator.new(config)
          display_manager = orchestrator.send(:create_display_manager)

          assert_instance_of DisplayManager, display_manager
        end
      end
    end
  end
end
