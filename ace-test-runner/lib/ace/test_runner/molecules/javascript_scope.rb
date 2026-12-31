# frozen_string_literal: true

require "pathname"
require "shellwords"
require_relative "../atoms/line_number_resolver"

module Ace
  module TestRunner
    module Molecules
      # Intersects declared files, modules and explicit selectors before loading an engine.
      class JavaScriptScope
        attr_reader :entry, :root, :target, :groups

        def initialize(repository, entry, options)
          @repository = repository
          @entry = entry
          @root = entry.fetch("path")
          @target = options[:target] || "fast"
          @options = options
          @policy = entry["policy"] || {}
        end

        def describe(list:)
          if list
            return {engine: "javascript", targets: targets, modules: modules.keys, executed: false,
                    configuration_required: !targets.key?(:fast) && entry["fast"] != false, detected_engines: entry["detected_engines"]}
          end

          plan = select!
          description = {engine: "javascript", target: target, modules: modules.keys, groups: plan,
                         files: plan.flat_map { |group| group.fetch(:files) }.uniq, executed: false}
          if plan.all? { |group| group[:expected_cases] }
            description[:expected_cases] = plan.sum { |group| group.fetch(:expected_cases) }
          end
          if @options[:with_deferred]
            description[:deferred] = targets.filter_map do |name, declarations|
              next if name.to_s == target

              {target: name.to_s, reason: "requires explicit target",
               groups: Array(declarations).filter_map do |item|
                 item.slice(:engine, :project, :browser, :files, :prerequisites, :expected_cases) if item.is_a?(Hash)
               end}
            end
          end
          description
        end

        def select!
          return @groups if @groups
          unless targets.key?(:fast) || (entry["fast"] == false && target != "fast")
            detected = Array(entry["detected_engines"]).join(", ")
            raise Error, "Missing Fast policy for #{entry.fetch('name')} (#{detected.empty? ? 'JavaScript' : detected}). Declare javascript.packages in .ace/test-runner/config.yml."
          end
          if @options[:filter] || @options[:seed] || @options[:direct] || @options[:per_file]
            raise Error, "This JavaScript scope requires a declared module or exact file selector"
          end

          declarations = targets.fetch(target.to_sym) do
            raise Error, "Unknown JavaScript target #{target.inspect} for #{entry.fetch('name')}. Use --list."
          end
          unless declarations.is_a?(Array) && declarations.any?
            raise Error, "JavaScript target #{target.inspect} for #{entry.fetch('name')} requires a nonempty group list"
          end

          selected = selectors
          files = selected.map { |selector| selector.fetch(:file) }.uniq
          native = @options[:native_cases]
          module_scope = selected_module
          all_groups = declarations.map { |declaration| resolve_group(declaration) }
          if module_scope[:projects]
            unknown_projects = module_scope[:projects] - all_groups.map { |group| group.fetch(:project) }
            raise Error, "Unknown JavaScript project #{unknown_projects.first.inspect} in module #{@options[:module]}" if unknown_projects.any?

            all_groups.select! { |group| module_scope[:projects].include?(group.fetch(:project)) }
          end
          claims = all_groups.flat_map do |group|
            group.fetch(:files).map { |file| group.values_at(:engine, :project) + [file] }
          end
          raise Error, "Conflicting test ownership in #{entry.fetch('name')} / #{target}" unless claims.uniq == claims
          owners = claims.group_by(&:last)
          conflict = owners.find { |_file, entries| entries.map(&:first).uniq.length > 1 }
          raise Error, "Conflicting JavaScript engines for #{conflict.first}" if conflict

          @groups = all_groups.filter_map do |group|
            original = group.fetch(:files)
            admitted = module_scope[:files] ? original & module_scope[:files] : original
            admitted &= files if files.any?
            if native
              cases = native.select do |item|
                item.values_at("engine", "project") == group.values_at(:engine, :project) &&
                  item["environment"] == group.fetch(:file_environments, {}).fetch(item["file"], group[:environment]) &&
                  admitted.include?(item["file"])
              end
              admitted &= cases.map { |item| item.fetch("file") }
            end
            next if admitted.empty?

            lines = selected.select { |selector| selector[:line] && admitted.include?(selector.fetch(:file)) }
            if (lines.any? || cases&.any?) && !group[:case_selection]
              sample = admitted.first
              fallback = group[:explicit_scope]
              fallback ||= ["ace-test", "--package", entry.fetch("name"), target, sample] unless group[:engine] == "playwright"
              suggestion = fallback ? "Run #{Shellwords.join(fallback)} explicitly." : "Declare a module for this browser project."
              raise Error, "Selection is indivisible in #{group.fetch(:project).inspect}. #{suggestion}"
            end

            count = group[:expected_cases] if original == admitted && lines.empty? && !cases
            group.merge(files: admitted, expected_cases: count).tap do |selection|
              selection[:lines] = lines.group_by { |item| item.fetch(:file) }.transform_values { |items| items.map { |item| item.fetch(:line) } } if lines.any?
              selection[:native_cases] = cases if cases&.any?
            end
          end
          unknown = files - @groups.flat_map { |group| group.fetch(:files) }
          unless unknown.empty?
            raise Error, "Test file is outside #{entry.fetch('name')} / #{target}: #{unknown.first}"
          end
          if native && native.tally != @groups.flat_map { |group| group.fetch(:native_cases, []) }.tally
            raise Error, "A saved JavaScript case no longer belongs to #{entry.fetch('name')} / #{target}"
          end
          selected.select { |selector| selector[:line] }.each do |selector|
            matches = @groups.count { |group| group.fetch(:files).include?(selector.fetch(:file)) }
            if matches != 1
              raise Error, "Line selector belongs to #{matches} projects: #{selector.values_at(:file, :line).join(':')}. Use an exact run issue."
            end
          end
          raise Error, "No test files in #{entry.fetch('name')} / #{target}" if @groups.empty?

          @groups
        end

        def node_executable(env, directory)
          env.fetch("PATH", "").split(File::PATH_SEPARATOR).each do |item|
            next if item.empty?

            path = File.expand_path(File.join(item, "node"), directory)
            return path if File.file?(path) && File.executable?(path)
          end
          raise Error, "Missing Node runtime for #{entry.fetch("name")}. Select the project's pinned toolchain."
        end

        def verify_local_installation!
          node_executable(ENV, root)
          {"vitest" => ["vitest", "Vitest"], "playwright" => ["@playwright/test", "Playwright"]}.each do |engine, (dependency, label)|
            next unless groups.any? { |group| group.fetch(:engine) == engine }

            manifest = Pathname.new(root).ascend.take_while do |path|
              path.to_s == @repository.root || path.to_s.start_with?(@repository.root + File::SEPARATOR)
            end.map { |path| path.join("node_modules", dependency, "package.json") }.find(&:file?)
            unless manifest && manifest.realpath.to_s.start_with?(@repository.root + File::SEPARATOR)
              raise Error, "Missing local #{label} for #{entry.fetch('name')}. Install the project's locked dependencies."
            end
          end
        end

        def launcher
          relative = @policy[:launcher]
          return unless relative

          unless relative.is_a?(String) && !Pathname.new(relative).absolute?
            raise Error, "JavaScript launcher must be repository-relative for #{entry.fetch('name')}"
          end
          repository_file(relative, "JavaScript launcher")
        end

        private

        def targets
          mapping(:targets)
        end

        def modules
          mapping(:modules)
        end

        def mapping(key)
          value = @policy.fetch(key, {})
          raise Error, "Expected JavaScript #{key} mapping for #{entry.fetch('name')}" unless value.is_a?(Hash)

          value
        end

        def resolve_group(group)
          engine = group.is_a?(Hash) && group[:engine]
          if (target == "e2e") != (engine == "playwright")
            raise Error, "Playwright requires the explicit e2e target and a declared browser project"
          end
          case engine
          when "vitest" then resolve_vitest(group)
          when "node" then resolve_node(group)
          when "script" then resolve_script(group)
          when "playwright" then resolve_playwright(group)
          else
            raise Error, "Declare a supported JavaScript engine in #{entry.fetch('name')} / #{target}"
          end
        end

        def resolve_vitest(group)
          unless group.is_a?(Hash) && group[:engine] == "vitest" && group[:project].is_a?(String) &&
              !group[:project].match?(/[?*\[\]{}]/) && group[:environment].is_a?(String) && !group[:environment].empty?
            raise Error, "JavaScript target #{target.inspect} requires a declared Vitest engine, exact project and environment"
          end
          workers = group.fetch(:workers, 1)
          unless workers.is_a?(Integer) && workers.between?(1, 8)
            raise Error, "Vitest workers must be an integer between 1 and 8"
          end
          workers = [workers, engine_worker_limit].min
          if group[:config] && group[:workspace_config]
            raise Error, "Choose one package or workspace Vitest config"
          end
          files = expand_patterns(group[:files])
          config = group[:config] && owned_file(group[:config])
          engine_root = root
          if group[:workspace_config]
            config = repository_file(group[:workspace_config], "Vitest workspace config")
            engine_root = @repository.root
          end
          if group[:scope] && !(group[:scope].is_a?(String) && !group[:scope].empty?)
            raise Error, "Vitest scope must name the verification owner"
          end
          group.slice(:engine, :project, :environment, :scope).merge(test_policy(group), workers: workers, config: config,
            engine_root: engine_root, files: files, file_environments: file_environments(group, files),
            skip_identities: skip_identities(group, files))
        end

        def engine_worker_limit
          suite = @repository.suite_config&.fetch("test_suite") || {}
          packages = suite.fetch("max_parallel", 1)
          total = suite.fetch("max_workers", packages)
          unless [packages, total].all? { |limit| limit.is_a?(Integer) && limit.positive? }
            raise Error, "Suite worker limits must be positive integers"
          end

          total / [packages, total].min
        end

        def file_environments(group, files)
          overrides = group.fetch(:file_environments, {})
          unless overrides.is_a?(Hash) && overrides.values.all? { |name| name.is_a?(String) && !name.empty? }
            raise Error, "Vitest file_environments must map test files to environments"
          end
          overrides.to_h do |file, name|
            path = owned_file(file.to_s)
            raise Error, "Vitest environment override is outside the group: #{file}" unless files.include?(path)

            [path, name]
          end
        end

        def skip_identities(group, files)
          skips = if group[:skip_policy]
            matching_skip_policy(group[:skip_policy], files)
          else
            group.fetch(:skip_identities, [])
          end
          unless skips.is_a?(Array) && skips.all? do |item|
            item.is_a?(Hash) && item[:name].is_a?(String) && item[:suite_path].is_a?(Array) &&
              item[:suite_path].all?(String) && (item[:parameter_row].nil? || item[:parameter_row].is_a?(String)) &&
              item[:occurrence].is_a?(Integer) && item[:occurrence].positive? &&
              item[:source_sha256].is_a?(String) && item[:source_sha256].match?(/\A[0-9a-f]{64}\z/)
          end
            raise Error, "Vitest skip_identities must declare the test and current source digest"
          end
          skips.map do |item|
            path = owned_file(item[:file])
            raise Error, "Vitest skip is outside the group: #{item[:file]}" unless files.include?(path)

            item.slice(:name, :suite_path, :parameter_row, :occurrence, :source_sha256).merge(file: path)
          end
        end

        def matching_skip_policy(relative, files)
          @skip_policies ||= {}
          entries = @skip_policies[relative] ||= begin
            path = repository_file(relative, "Vitest skip policy")
            data = JSON.parse(File.read(path), symbolize_names: true)
            unless data.is_a?(Array) && data.all? { |item| item.is_a?(Hash) && item[:file].is_a?(String) }
              raise Error, "Vitest skip policy must contain file-bound JSON entries"
            end

            data.group_by { |item| File.join(@repository.root, item.fetch(:file)) }
          end
          files.flat_map do |file|
            entries.fetch(file, []).map { |item| item.merge(file: file.delete_prefix(root + File::SEPARATOR)) }
          end
        rescue JSON::ParserError
          raise Error, "Cannot read the Vitest skip policy: #{relative}"
        end

        def resolve_node(group)
          project = group.fetch(:project, "node")
          unless project.is_a?(String) && !project.empty?
            raise Error, "Node test group requires a project name"
          end
          test_policy(group).merge(engine: "node", project: project, environment: "node",
            files: expand_patterns(group[:files]))
        end

        def resolve_playwright(group)
          project = group[:project]
          browser = group[:browser]
          prerequisites = group.fetch(:prerequisites, [])
          unless project.is_a?(String) && project.match?(/\A[\w.-]+\z/) && %w[chromium webkit firefox].include?(browser) &&
              prerequisites.is_a?(Array) && prerequisites.uniq == prerequisites &&
              prerequisites.all? { |name| name.is_a?(String) && name != project && name.match?(/\A[\w.-]+\z/) }
            raise Error, "Declare an exact Playwright project, browser and prerequisite names for e2e"
          end
          test_policy(group).merge(engine: "playwright", project: project, environment: browser, browser: browser,
            config: owned_file(group[:config]), files: expand_patterns(group[:files]), prerequisites: prerequisites,
            explicit_scope: browser_command(project))
        end

        def browser_command(project)
          command = ["ace-test", "--package", entry.fetch("name"), "e2e"]
          name, = modules.find { |_name, declaration| declaration.is_a?(Hash) && declaration[:projects] == [project] }
          return command + ["--module", name.to_s] if name

          command if targets.fetch(:e2e).one?
        end

        def resolve_script(group)
          operation = group[:operation]
          args = group.fetch(:args, [])
          unless operation.is_a?(String) && !operation.empty? && args.is_a?(Array) && args.all? { |arg| arg.is_a?(String) }
            raise Error, "Script group requires an operation name and an argument list"
          end
          file = owned_file(group[:script])
          resolved = {engine: "script", project: operation, environment: "node", files: [file], args: args}
          return resolved unless group[:case_receipt]

          phases = group[:case_receipt]
          unless phases.is_a?(Array) && phases.any? && phases.uniq == phases &&
              phases.all? { |phase| phase.is_a?(String) && phase.match?(/\A[a-z][a-z0-9-]*\z/) }
            raise Error, "Script case receipts require an ordered list of native Vitest phases"
          end
          resolved.merge(case_receipt: phases)
        end

        def test_policy(group)
          count = group[:expected_cases]
          if count && !(count.is_a?(Integer) && count.positive?)
            raise Error, "expected_cases must be a positive integer in #{entry.fetch('name')} / #{target}"
          end
          case_selection = group.fetch(:case_selection, false)
          raise Error, "case_selection must be boolean" unless [true, false].include?(case_selection)

          allowed = group.fetch(:allowed_skips, [])
          unless allowed.is_a?(Array) && allowed.all? { |item| item.is_a?(String) && !item.empty? }
            raise Error, "allowed_skips must list native test IDs"
          end
          {expected_cases: count, allowed_skips: allowed, case_selection: case_selection}
        end

        def selectors
          selected = Array(@options[:files]).map do |arg|
            selection = Atoms::LineNumberResolver.parse_file_with_line(arg)
            selection.merge(file: owned_file(selection.fetch(:file), absolute: true))
          end.uniq
          if selected.any? { |selector| selector[:line] } && selected.any? { |selector| selector[:line].nil? }
            raise Error, "Choose whole files or exact file:line selectors"
          end
          selected
        end

        def selected_module
          name = @options[:module]
          return {} unless name

          declaration = modules.fetch(name.to_sym) { raise Error, "Unknown JavaScript module #{name.inspect}. Use --list." }
          return {files: expand_patterns(declaration)} if declaration.is_a?(Array)

          projects = declaration[:projects] if declaration.is_a?(Hash)
          unless projects.is_a?(Array) && projects.any? && projects.all? { |project| project.is_a?(String) && !project.empty? }
            raise Error, "Module #{name.inspect} requires an exact project list"
          end
          module_scope = {projects: projects}
          module_scope[:files] = expand_patterns(declaration[:files]) if declaration[:files]
          module_scope
        end

        def expand_patterns(patterns)
          unless patterns.is_a?(Array) && patterns.any? && patterns.all? { |item| item.is_a?(String) && !item.empty? }
            raise Error, "Declare nonempty file patterns for #{entry.fetch('name')} / #{target}"
          end
          patterns.flat_map do |pattern|
            if Pathname.new(pattern).absolute? || pattern.split("/").any? { |part| part == ".." || part == "node_modules" }
              raise Error, "Test pattern must stay inside #{entry.fetch('name')}: #{pattern}"
            end
            files = Dir.glob(pattern, base: root).select { |file| File.file?(File.join(root, file)) }
            raise Error, "Test pattern matches no files in #{entry.fetch('name')}: #{pattern}" if files.empty?

            files.map { |file| owned_file(file) }
          end.uniq.sort
        end

        def owned_file(file, absolute: false)
          if !file.is_a?(String) || (!absolute && Pathname.new(file).absolute?)
            raise Error, "Expected package-relative file in #{entry.fetch('name')}"
          end
          path = File.realpath(File.expand_path(file, root))
          unless path.start_with?(root + File::SEPARATOR) && File.file?(path) && @repository.owner_of(path) == root &&
              !path.delete_prefix(root + File::SEPARATOR).split("/").include?("node_modules")
            raise Error, "Test file is outside ownership of #{entry.fetch('name')}: #{file}"
          end
          path
        rescue SystemCallError
          raise Error, "Cannot read test file in #{entry.fetch('name')}: #{file}"
        end

        def repository_file(file, label)
          unless file.is_a?(String) && !Pathname.new(file).absolute? && !file.split("/").include?("..")
            raise Error, "#{label} must be repository-relative for #{entry.fetch('name')}"
          end
          path = File.realpath(File.expand_path(file, @repository.root))
          unless path.start_with?(@repository.root + File::SEPARATOR) && File.file?(path) &&
              !path.delete_prefix(@repository.root + File::SEPARATOR).split("/").include?("node_modules")
            raise Error, "#{label} must stay inside the repository: #{file}"
          end
          path
        rescue SystemCallError
          raise Error, "#{label} is unavailable: #{file}"
        end
      end
    end
  end
end
