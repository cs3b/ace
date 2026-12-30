# frozen_string_literal: true

module Ace
  module TestRunner
    module Molecules
      # Combine the Minitest reporter's results with the observed process outcome.
      # Never interpret test output as evidence of completion or assertion counts.
      module MinitestVerdict
        module_function

        def apply(result, observation, options, files:)
          cases = observation.fetch(:cases)
          status = result.fetch(:status)
          if status.respond_to?(:termsig) && status.termsig == Signal.list.fetch("INT")
            raise Interrupt
          end
          expected_exit = cases.any? { |entry| %w[failed error].include?(entry[:status]) } ? 1 : 0
          reason = if result[:timed_out]
            "Test execution timed out"
          else
            incomplete_reason(observation, status, expected_exit, options)
          end
          exit_code = reason ? 2 : expected_exit
          groups = if reason
            selection = options[:selection_plan]
            [{kind: result[:timed_out] ? "timeout" : "incomplete", files: files,
              identities: selection&.qualified? ? selection.identities : nil,
              reason: reason, diagnostic: result[:stderr].to_s.lines.first.to_s.strip}]
          else
            []
          end
          result.merge(cases: cases, exit_code: exit_code, success: exit_code.zero?, incomplete_groups: groups,
            stderr: [result[:stderr], reason].compact.reject(&:empty?).join("\n"))
        end

        def incomplete_reason(observation, status, expected_exit, options)
          if status.respond_to?(:termsig) && status.termsig
            return "Minitest terminated by SIG#{Signal.signame(status.termsig) || status.termsig}"
          end
          return "No completed Minitest observation" unless observation[:complete]
          return "Minitest exit #{status.exitstatus.inspect} disagrees with observed cases" unless status.exitstatus == expected_exit

          cases = observation.fetch(:cases)
          return "Selected test files produced no executed tests" if cases.empty?
          skips = cases.select { |entry| entry[:status] == "skipped" }
          unexpected = skips.reject { |entry| approved_skip?(entry, options.fetch(:allowed_skips, {})) }
          if unexpected.any?
            names = unexpected.map { |entry| "#{entry[:class_name]}##{entry[:name]}" }
            "Unexpected skipped tests: #{names.join(", ")}"
          end
        end

        def approved_skip?(entry, allowed)
          identity = "#{entry[:class_name]}##{entry[:name]}"
          allowed.any? do |platform, identities|
            File.fnmatch?(platform.to_s, RUBY_PLATFORM) && identities.include?(identity)
          end
        end

        def interrupt(result)
          result.merge(success: false, exit_code: 130,
            stderr: [result[:stderr], "Test execution interrupted"].compact.reject(&:empty?).join("\n"),
            incomplete_groups: result.fetch(:incomplete_groups) +
              [{kind: "interrupt", files: result.fetch(:pending_files), reason: "Test execution interrupted"}])
        end

        def failures(cases, root: Dir.pwd)
          cases.filter_map do |entry|
            next unless %w[failed error].include?(entry.fetch(:status))

            file, line = entry.values_at(:file, :line)
            trace = entry.fetch(:backtrace, [])
            location = trace.filter_map { |frame| /\A(.+\.rb):(\d+)/.match(frame) }.find do |frame|
              frame[1] == file || (frame[1].start_with?(root + "/") && !frame[1].include?("/.ace-local/"))
            end
            if location
              file, line = location[1], location[2].to_i
            end
            message = entry.fetch(:message, "")
            {
              type: entry[:status] == "failed" ? :failure : :error,
              test_name: "#{entry[:class_name]}##{entry[:name]}", message: message,
              location: file && line ? {file: file, line: line} : nil, backtrace: trace,
              full_content: [message, *trace].join("\n")
            }
          end
        end

        def summary(cases)
          counts = cases.map { |entry| entry[:status] }.tally
          # Grouping by outcome avoids counting failure messages and TAP fragments.
          {
            runs: cases.size, assertions: cases.sum { |entry| entry.fetch(:assertions) },
            failures: counts.fetch("failed", 0), errors: counts.fetch("error", 0),
            skips: counts.fetch("skipped", 0), passed: counts.fetch("passed", 0)
          }
        end
      end
    end
  end
end
