# frozen_string_literal: true

require "fileutils"
require "open3"
require_relative "task_plan_context"
require "ace/b36ts"

module Ace
  module Task
    module Molecules
      # Assembles and persists prompt files for task plan generation.
      # System prompt = planning workflow plus the legacy project preset on unmapped projects.
      # User prompt = task spec and explicit bundle, followed by any mapped context.
      # Config files saved alongside output for debugging/introspection.
      # Files stored in .ace-local/task/<task-id>/prompts/.
      class TaskPlanPromptBuilder
        def initialize(task:, cache_dir:)
          @task = task
          @context = TaskPlanContext.new(task)
          @cache_dir = cache_dir
        end

        # Returns { system_file: path, prompt_file: path }
        def build
          FileUtils.mkdir_p(prompts_dir)
          timestamp = Ace::B36ts.encode(Time.now.utc, format: :"2sec")

          {
            system_file: build_system_prompt(timestamp),
            prompt_file: build_user_prompt(timestamp)
          }
        end

        private

        def prompts_dir
          File.join(@cache_dir, "prompts")
        end

        def build_system_prompt(timestamp)
          config_path = File.join(prompts_dir, "#{timestamp}-system.config.md")
          output_path = File.join(prompts_dir, "#{timestamp}-system.md")
          write_system_config(config_path)
          run_ace_bundle(config_path, output_path)
          output_path
        end

        def build_user_prompt(timestamp)
          config_path = File.join(prompts_dir, "#{timestamp}-user.config.md")
          output_path = File.join(prompts_dir, "#{timestamp}-user.md")
          FileUtils.cp(@task.file_path, config_path)
          packet = @context.load if @context.mapped?
          run_ace_bundle(@task.file_path, output_path)
          File.open(output_path, "a") { |file| file.puts "\n\n", packet.content } if packet
          output_path
        end

        def write_system_config(path)
          config = <<~CONFIG
            ---
            bundle:
              params:
                format: markdown-xml
              base: tmpl://agent/plan-mode
              sections:
                workflow:
                  title: Planning Workflow
                  files:
                    - wfi://task/plan
                project_context:
                  title: Project Context
                  presets:
                    - project
                repeat_instruction:
                  title: Plan Mode Reminder
                  files:
                    - tmpl://agent/plan-mode
            ---
          CONFIG
          if @context.mapped?
            document = YAML.safe_load(config)
            document.fetch("bundle").fetch("sections").delete("project_context")
            config = YAML.dump(document) + "---\n"
          end
          File.write(path, config)
        end

        def run_ace_bundle(input, output_path)
          checkout_binstub = File.expand_path("../../../../../bin/ace-bundle", __dir__)
          executable = File.file?(checkout_binstub) ? checkout_binstub : Gem.bin_path("ace-bundle", "ace-bundle")
          _stdout, status = Open3.capture2(executable, input, "--format", "markdown-xml", "--output", output_path)
          unless status.success?
            raise Ace::Support::Cli::Error.new("ace-bundle failed for: #{input}")
          end
        rescue Errno::ENOENT
          raise Ace::Support::Cli::Error.new("ace-bundle not found (required for prompt building)")
        end
      end
    end
  end
end
