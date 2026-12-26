# frozen_string_literal: true

require "ace/bundle"
require "digest"
require_relative "task_config_loader"

module Ace
  module Task
    module Molecules
      # Planning consumes the same map as onboarding. Task hints cannot add commands.
      class TaskPlanContext
        def initialize(task)
          @task = task
          finder = Ace::Support::Fs::Molecules::ProjectRootFinder
          @root = TaskConfigLoader.project_root
          repository = finder.new(markers: %w[.git .hg .svn]).find
          @loader = Ace::Bundle::Organisms::ContextBundle.new(root: @root, allow_commands: true)
          @mapped = @loader.configured?
          # Match onboarding's trust boundary. A nested marker cannot authorize
          # a different map, and an outer map cannot supply a nested task.
          if repository && !File.identical?(@root, repository) &&
              (@mapped || Ace::Bundle::Organisms::ContextBundle.new(root: repository).configured?)
            raise Ace::Support::Cli::Error, "Task project root #{@root} differs from map root #{repository}. " \
              "Select the intended project explicitly before planning."
          end
          metadata = task.respond_to?(:metadata) ? task.metadata || {} : {}
          if metadata.key?("plan_context") && !@mapped
            raise Ace::Support::Cli::Error, "plan_context requires .ace/bundle/context.yml"
          end
          @options = metadata.fetch("plan_context", {})
          unless @options.is_a?(Hash) && (@options.keys - %w[modules paths view required]).empty?
            raise Ace::Support::Cli::Error, "Expected plan_context with modules, paths, view or required"
          end
        end

        def mapped?
          @mapped
        end

        def load(preview: false)
          @loader.load(modules: @options.fetch("modules", []), paths: @options.fetch("paths", []),
            view: @options["view"], required_files: @options.fetch("required", []), preview: preview)
        rescue Ace::Bundle::PresetLoadError, SystemCallError => e
          raise Ace::Support::Cli::Error, e.message
        end

        # Preview validates boundaries and computes ownership without executing commands.
        def fingerprint
          return unless mapped?

          packet = load(preview: true)
          files = packet.files.map { |entry| File.join(@root, entry.fetch(:path)) }
          files << File.join(@root, Ace::Bundle::Organisms::ContextBundle::MAP) << @task.file_path
          digest = Digest::SHA256.new.update(packet.content)
          files.each { |file| digest.update(Digest::SHA256.file(file).digest) }
          digest.hexdigest
        end
      end
    end
  end
end
