# frozen_string_literal: true

require "ace/support/cli"
require_relative "../../molecules/task_plan_cache"
require_relative "../../molecules/task_plan_generator"
require_relative "../../molecules/task_plan_policy"
require_relative "../../molecules/task_config_loader"
require_relative "../../organisms/task_manager"

module Ace
  module Task
    module CLI
      module Commands
        # ace-support-cli Command class for ace-task plan
        class Plan < Ace::Support::Cli::Command
          include Ace::Support::Cli::Base

          desc <<~DESC.strip
            Resolve or generate a task implementation plan

            Reuses fresh cached plans when available, otherwise regenerates.
            Refuses (exit 1, before any model call) when the project model
            policy declares llm.policy.planning: inline.
          DESC

          example [
            "q7w                          # Reuse fresh plan or generate new",
            "q7w --refresh                # Force regeneration",
            "q7w --content                # Print full plan content",
            "q7w --timeout 30             # Fail fast if plan generation stalls",
            "q7w --model gemini:flash-latest  # Override planning model"
          ]

          argument :ref, required: true, desc: "Task reference (full ID, short ref, or suffix)"

          option :preview, type: :boolean, desc: "Preview mapped planning sources without running commands or a model"
          option :context, type: :boolean, desc: "Load mapped project context for local planning without a model"
          option :refresh, type: :boolean, desc: "Force plan regeneration"
          option :content, type: :boolean, desc: "Print full plan content instead of path"
          option :model, type: :string, desc: "Provider:model override for plan generation"
          option :timeout, type: :integer, desc: "LLM request timeout in seconds for plan generation"

          option :quiet, type: :boolean, aliases: %w[-q], desc: "Suppress non-essential output"
          option :verbose, type: :boolean, aliases: %w[-v], desc: "Show verbose output"
          option :debug, type: :boolean, aliases: %w[-d], desc: "Show debug output"

          class << self
            attr_accessor :generator_class
          end

          def call(ref:, **options)
            Molecules::TaskPlanPolicy.refuse_external_planning!

            task = resolve_task(ref)
            context = Molecules::TaskPlanContext.new(task)
            if options[:preview] || options[:context]
              if %i[preview context model timeout refresh content].count { |key| options[key] } > 1
                raise Ace::Support::Cli::Error, "Use --preview or --context alone"
              end
              if task.metadata&.key?("bundle")
                puts "Task bundle is separate. Inspect bundle presets, files and commands before loading."
                if Array(task.metadata.dig("bundle", "presets")).include?("project")
                  puts "Explicit project preset requests full context during delegated planning."
                end
              end
              unless context.mapped?
                puts "No map configured. Use ace-bundle project for project context."
                return
              end
              puts context.load(preview: !!options[:preview]).content
              return
            end
            fingerprint = context.fingerprint
            cache = Molecules::TaskPlanCache.new(task_id: task.id)
            config = Molecules::TaskConfigLoader.load

            plan_path = cache.resolve_latest_plan
            refresh = options[:refresh]

            unless refresh
              if plan_path && cache.fresh?(plan_path, task_file: task.file_path, fingerprint: fingerprint)
                output_plan(plan_path, options)
                return
              end
            end

            context_files = capture_context_files(task)
            model = options[:model] || default_model(config)
            generator = plan_generator(model, timeout: options[:timeout])
            content = generator.generate(
              task: task,
              context_files: context_files,
              cache_dir: cache.cache_dir
            )
            plan_path = cache.write_plan(
              content: content,
              model: model,
              task_file: task.file_path,
              context_files: context_files,
              fingerprint: fingerprint,
              prompt_files: generator.prompt_paths
            )

            output_plan(plan_path, options)
          end

          private

          def resolve_task(ref)
            manager = Organisms::TaskManager.new
            task = manager.show(ref)
            return task if task

            raise Ace::Support::Cli::Error.new("Task '#{ref}' not found. Run `ace-task list` to discover valid refs.")
          end

          def capture_context_files(task)
            files = Array(task.metadata.dig("bundle", "files"))
            project_root = Molecules::TaskConfigLoader.project_root
            expanded = files.map { |path| File.expand_path(path, project_root) }.uniq
            resolved = expanded.select { |path| File.file?(path) }

            missing = expanded - resolved
            missing.each { |path| warn "Warning: context file not found: #{path}" } if missing.any?

            resolved
          end

          def output_plan(plan_path, options)
            if options[:content]
              puts File.read(plan_path)
            else
              puts plan_path
            end
          end

          def plan_generator(model, cli_args: nil, timeout: nil)
            klass = self.class.generator_class || Molecules::TaskPlanGenerator
            kwargs = {model: model, cli_args: cli_args}
            kwargs[:timeout] = timeout if timeout
            klass.new(**kwargs)
          end

          def default_model(config)
            config.dig("task", "plan", "model") || "role:planner"
          end
        end
      end
    end
  end
end
