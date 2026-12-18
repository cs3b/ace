# frozen_string_literal: true

require "ace/support/cli"

module Ace
  module Task
    module CLI
      module Commands
        # ace-support-cli Command class for ace-task show
        class Show < Ace::Support::Cli::Command
          include Ace::Support::Cli::Base

          desc <<~DESC.strip
            Show task details

            Displays a task by reference (full ID like 8pp.t.q7w, short t.q7w, or suffix q7w).
          DESC

          example [
            "q7w                           # Show by suffix shortcut",
            "8pp.t.q7w                     # Show by full ID",
            "t.q7w                         # Show by short reference",
            "q7w --path                    # Print file path only",
            "q7w --content                 # Print raw markdown content",
            "q7w --tree                    # Show parent + subtask tree"
          ]

          argument :ref, required: true, desc: "Task reference (full ID, short ref, or suffix)"

          option :path, type: :boolean, desc: "Print file path only"
          option :require_unique, type: :boolean, desc: "Fail if the reference matches more than one task"
          option :content, type: :boolean, desc: "Print raw markdown content"
          option :tree, type: :boolean, desc: "Show parent + subtask tree view"

          option :root, type: :string, aliases: %w[-r], desc: "Exact task root directory (overrides project config)"

          option :quiet, type: :boolean, aliases: %w[-q], desc: "Suppress non-essential output"
          option :verbose, type: :boolean, aliases: %w[-v], desc: "Show verbose output"
          option :debug, type: :boolean, aliases: %w[-d], desc: "Show debug output"

          def call(ref:, **options)
            manager = if options[:root]
              Ace::Task::Organisms::TaskManager.new(root_dir: File.expand_path(options[:root]))
            else
              Ace::Task::Organisms::TaskManager.new
            end
            task = if options[:require_unique]
              manager.show(ref) do |matches|
                candidates = matches.map { |match| "#{match.id} (#{match.dir_path})" }
                raise Ace::Support::Cli::Error.new("Ambiguous task '#{ref}': #{candidates.join(", ")}")
              end
            else
              manager.show(ref)
            end

            unless task
              raise Ace::Support::Cli::Error.new("Task '#{ref}' not found")
            end

            if options[:require_unique] && task.metadata["id"] && task.metadata["id"] != task.id
              raise Ace::Support::Cli::Error.new("Task '#{task.id}' has a mismatched spec ID in #{task.file_path}")
            end

            if options[:path]
              puts task.file_path
            elsif options[:content]
              puts File.read(task.file_path)
            else
              puts Molecules::TaskDisplayFormatter.format(task, show_content: false)
            end
          rescue Molecules::TaskLoader::AmbiguousSpecError => e
            raise Ace::Support::Cli::Error, e.message
          end
        end
      end
    end
  end
end
