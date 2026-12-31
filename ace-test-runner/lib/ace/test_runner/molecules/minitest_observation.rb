# frozen_string_literal: true

require "json"
require "minitest"

module Ace
  module TestRunner
    module Molecules
      # Record engine results independently of the test process's user-facing output.
      class MinitestObservation < Minitest::AbstractReporter
        STATUS = {"." => :passed, "F" => :failed, "E" => :error, "W" => :error, "S" => :skipped}.freeze

        module ReporterHook
          def init_plugins(options)
            super
            observation = MinitestObservation.current
            reporter << observation if observation
          end
        end

        class << self
          attr_accessor :current

          def capture(observation)
            previous = current
            self.current = observation
            yield
          ensure
            self.current = previous
          end

          def read(path)
            document = JSON.parse(File.read(path), symbolize_names: true)
            raise ArgumentError, "Invalid Minitest observation" unless document.is_a?(Hash)
            cases = document.fetch(:cases)
            raise ArgumentError, "Invalid Minitest observation" unless cases.is_a?(Array) &&
              cases.all? { |entry| valid_case?(entry) } && [true, false].include?(document[:complete])

            document
          rescue SystemCallError, JSON::ParserError, TypeError, KeyError, ArgumentError
            {complete: false, cases: []}
          end

          private

          def valid_case?(entry)
            entry.is_a?(Hash) && %i[class_name name].all? { |field| entry[field].is_a?(String) } &&
              STATUS.value?(entry[:status].to_s.to_sym) &&
              entry[:assertions].is_a?(Integer) && entry[:assertions] >= 0
          end
        end

        Minitest.singleton_class.prepend(ReporterHook)

        def initialize
          super
          @cases = []
          @complete = false
          @mutex = Mutex.new
        end

        def record(result)
          file, line = result.source_location if result.respond_to?(:source_location)
          status = STATUS.fetch(result.result_code)
          entry = {
            class_name: result.class_name.to_s, name: result.name.to_s, file: file, line: line,
            assertions: result.assertions, duration: result.time, seed: Minitest.seed, status: status.to_s
          }
          if status == :skipped
            entry[:reason] = result.failure.message.to_s.encode("UTF-8", invalid: :replace, undef: :replace)
          elsif result.failure
            entry[:message] = result.failure.message.to_s.encode("UTF-8", invalid: :replace, undef: :replace)
            entry[:backtrace] = Array(result.failure.backtrace)
          end
          @mutex.synchronize { @cases << entry }
        end

        def report
          @complete = true
        end

        def snapshot
          {complete: @complete, cases: @cases.dup}
        end

        def publish(path)
          File.open(path, "wx") { |file| file.write(JSON.generate(snapshot)) }
        end
      end
    end
  end
end
