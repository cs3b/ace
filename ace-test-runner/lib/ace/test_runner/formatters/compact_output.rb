# frozen_string_literal: true

module Ace
  module TestRunner
    module Formatters
      # Shared console budget for the entire invocation.
      module CompactOutput
        BYTE_LIMIT = 1024
        LINE_LIMIT = 5
        ANSI_CONTROL = /\e\[[0-?]*[ -\/]*[@-~]/
        SECRET_VALUE = /\b([\w-]*(?:token|secret|password|api[_-]?key|credential)[\w-]*\s*[:=]\s*)(?:"[^"]*"|'[^']*'|[^\s,;]+)/i
        module_function

        def counts(passed:, total:, failed:, skipped:, operations:, operation_failures:, reused_operations: nil)
          parts = []
          if total.positive? || operations.zero?
            parts << "#{passed}/#{total} passed, #{failed} failed, #{skipped} skipped"
          end
          if operations.positive?
            details = []
            details << "#{operation_failures} failed" if operation_failures.positive?
            unless reused_operations.nil?
              details << "#{operations - reused_operations} fresh" << "#{reused_operations} reused"
            end
            label = (operations == 1) ? "1 operation" : "#{operations} operations"
            parts << (details.empty? ? label : "#{label} (#{details.join(", ")})")
          end
          parts.join(", ")
        end

        def secrets_for(environment)
          environment.overrides.filter_map do |key, value|
            value if environment.credential_like?(key) && !value.empty?
          end.sort_by { |value| -value.size }
        end

        def redact(value, secrets)
          text = value.to_s.encode("UTF-8", invalid: :replace, undef: :replace)
          secrets.reduce(text) { |message, secret| message.gsub(secret, "[redacted]") }
            .gsub(SECRET_VALUE, '\1[redacted]')
        end

        def clean(text)
          text.to_s.encode("UTF-8", invalid: :replace, undef: :replace)
            .gsub(ANSI_CONTROL, "").gsub(/[[:cntrl:]]/, " ")
            .gsub(SECRET_VALUE, '\1[redacted]').gsub(/\s+/, " ").strip
        end

        def truncate(text, budget)
          return "" unless budget.positive?
          return text if text.bytesize <= budget
          return text.byteslice(0, budget).scrub("") if budget < 4

          text.byteslice(0, budget - 3).scrub("").rstrip + "…"
        end

        def message(heading, report: nil, issues: [], success: false)
          path = Array(report).filter_map do |candidate|
            next if candidate.empty? || candidate.bytesize > BYTE_LIMIT - 96
            next unless candidate.valid_encoding? && !candidate.match?(/[[:cntrl:]]|#{SECRET_VALUE}/)

            candidate
          end.first
          pointer = path && "Details: #{path}"
          lines = []
          if success
            suffix = pointer ? " | #{pointer}" : ""
            return truncate(clean(heading), BYTE_LIMIT - suffix.bytesize - 1) + suffix + "\n"
          end

          room = BYTE_LIMIT - (pointer ? pointer.bytesize + 1 : 0)
          ([heading] + issues).take(LINE_LIMIT - (pointer ? 1 : 0)).each do |text|
            break if room <= 1

            line = truncate(clean(text), room - 1)
            next if line.empty?

            room -= line.bytesize + 1
            lines << line
          end
          lines << pointer if pointer
          lines.join("\n") + "\n"
        end
      end
    end
  end
end
