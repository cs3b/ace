# frozen_string_literal: true

require "shellwords"

require "rake"
require "rake/tasklib"

# Rakefiles load this file directly in a fresh process; load the runner
# namespace explicitly (models, molecules, atoms, error classes) instead of
# relying on another entrypoint having required it first.
require_relative "../test_runner"

module Ace
  module TestRunner
    # Custom Rake task that uses ace-test instead of standard Minitest runner
    # This allows seamless integration with existing Rake workflows
    class RakeTask < Rake::TaskLib
      attr_accessor :name, :description, :libs, :pattern, :verbose, :format,
        :warning, :loader, :options, :test_files

      def initialize(name = :test)
        @name = name
        @description = "Run tests with ace-test"
        @libs = %w[test lib]
        @pattern = "test/**/*_test.rb"
        @verbose = false
        @format = nil
        @warning = false
        @loader = nil
        @options = nil
        @test_files = nil

        yield self if block_given?
        define
      end

      def define
        desc @description
        task @name do
          run_tests
        end
      end

      private

      def run_tests
        # Build ace-test command
        command = build_command

        puts command if verbose

        # Launch ace-test from a hermetic fixture environment: ambient LAB_*,
        # ACE_*/provider and user configuration never reaches the test run.
        fixture_environment = Molecules::FixtureEnvironment.new(
          policy: Models::EnvironmentPolicy.new,
          parent_env: ENV.to_h
        ).build
        # unsetenv_others makes the fixture environment the entire child
        # environment (system merges onto the parent by default).
        success = system(fixture_environment.env, command, unsetenv_others: true)

        # Exit with proper code for CI/CD
        exit($?&.exitstatus || 2) unless success
      ensure
        fixture_environment&.cleanup
      end

      def build_command
        cmd = ["ace-test", "--package", Shellwords.escape(Dir.pwd)]

        # Add format if specified
        cmd << "--format" << format if format

        # Add verbose flag
        cmd << "--verbose" if verbose

        # Handle TEST environment variable (specific test file)
        if ENV["TEST"]
          cmd << ENV["TEST"]
        elsif test_files
          # Handle explicit test files
          cmd.concat(Array(test_files))
        elsif pattern
          # Use pattern to find files (ace-test will handle this internally)
          # For now, we'll let ace-test use its default detection
        end

        # Handle TESTOPTS environment variable
        if ENV["TESTOPTS"]
          # Parse TESTOPTS and add to command
          opts = ENV["TESTOPTS"].split(/\s+/)
          cmd.concat(opts)
        end

        # Add any additional options
        cmd.concat(Array(options)) if options

        cmd.join(" ")
      end
    end
  end
end
