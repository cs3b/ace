# frozen_string_literal: true

require_relative "test_orchestrator"
require_relative "../molecules/report_storage"
require "json"
require "securerandom"

module Ace
  module TestRunner
    module Organisms
      # Routes a repository-wide Fast check through the existing suite runner.
      # Package workers and explicit selectors stay on the package runner.
      class TestDispatch
        WORKER_OPTIONS = %i[module filter config_path profile max_display direct subprocess per_file seed
          verbose format report_dir color fail_fast save_reports].freeze

        def initialize(repository, options)
          @repository = repository
          @options = options
        end

        def call
          if @options[:list] && @options[:plan]
            raise Error, "Choose either --list or --plan"
          end

          if @options[:base] && !@options[:affected]
            raise Error, "--base requires --affected"
          end
          return run_full if @options[:target] == "full"
          if %w[system all-with-e2e].include?(@options[:target])
            raise Error, "Unsupported target: #{@options[:target]}. Use an explicit project test target."
          end
          return resume_run if @options[:resume]
          return check_affected if @options[:affected]
          if @options[:failed]
            return repeat_failures
          elsif @options[:issue]
            raise Error, "An issue requires --failed and a saved run ID"
          end

          bind_file_owner
          if (cases = Molecules::ExecutionEvidence.native_selection(@options[:package_dir]))
            @options[:native_cases] = cases
          end
          global = @repository.global_fast?(@options)
          if global && @repository.packages.any? && !standalone_javascript?
            return inspect_or_run_suite
          end
          if !@options[:package_dir] && !@options[:module] && !@options[:filter] && @options[:target] &&
              (scopes = @repository.javascript.global_targets[@options[:target].to_sym])
            return run_global_target(scopes)
          end
          if !global && !@options[:package_dir] && @options[:module] && @repository.javascript.packages.any?
            return run_named_module
          end

          @options[:package_dir] ||= @repository.root if global
          @options[:package_dir] ||= @repository.root if @repository.javascript.find(@repository.root)
          @options[:repository_root] = repository_for_package(@options[:package_dir])
          reject_excluded_package
          return write_plan([describe(@options)], []) if informational?
          return run_javascript if @repository.javascript.find(@options[:package_dir])

          nil
        end

        private

        def run_full
          if %i[affected failed issue resume files package_dir module filter config_path report_dir list].any? { |key| @options[key] } ||
              !@options.fetch(:save_reports, true)
            raise Error, "Full uses the pinned project declaration. Remove the additional scope."
          end
          require_relative "../molecules/protected_full"
          config = Dir.chdir(@repository.root) { Molecules::ConfigLoader.new.load }
          declarations = config.dig(:protected_full, :groups) || []
          unless declarations.is_a?(Array) && declarations.all? do |item|
            item.is_a?(Hash) && %i[id package target].all? { |key| item[key].is_a?(String) && !item[key].empty? } &&
              !%w[full system all-with-e2e].include?(item[:target])
          end
            raise Error, "Declare protected_full.groups with specific package and target names"
          end
          declarations = declarations.map { |group| group.transform_keys(&:to_s) }
          if declarations.map { |group| group.fetch("id") }.uniq.size != declarations.size
            raise Error, "Protected Full groups require unique IDs"
          end
          suite = @repository.suite_config&.fetch("test_suite") || {}
          if !@options[:plan]
            report_root = protected_report_root(suite, config)
            raise Error, "Protected Full has no declared groups. Configure protected_full.groups." if declarations.empty?
            controller = Molecules::ProtectedFull.new(@repository, declarations, report_root: report_root)
          end

          packages, entries = full_plan(declarations, preflight: !@options[:plan])
          if @options[:plan]
            missing = ["protected controller execution context"]
            missing << "protected_full.groups declaration" if declarations.empty?
            obligations = config.dig(:protected_full, :controller_obligations) || []
            unless obligations.is_a?(Array) && obligations.all? { |name| name.is_a?(String) && !name.empty? }
              raise Error, "Declare protected_full.controller_obligations as names of controller-owned checks"
            end
            return write_plan(entries, [], details: {target: "full", protected: true,
              prerequisites: missing, controller_obligations: obligations})
          end

          controller.begin_run
          suite = suite.merge(
            "test_options" => (suite["test_options"] || {}).merge("report_dir" => report_root),
            "protected" => controller, "max_parallel" => 1, "environment" => controller.environment)
          run_suite(suite, packages, "full", lineage: {kind: "protected", job: controller.job_id})
        ensure
          controller&.close
        end

        # Checkpoints and the suite must use the same normalized storage root.
        def protected_report_root(suite, config)
          path = suite.dig("test_options", "report_dir") || config.dig(:defaults, :report_dir) || ".ace-local/test/reports"
          raise Error, "Invalid protected report directory" unless path.is_a?(String) && !path.strip.empty?

          File.expand_path(path, @repository.root)
        end

        def full_plan(declarations, preflight:)
          declarations.map do |definition|
            name = definition.fetch("package")
            path = @repository.resolver.resolve(name)
            unless path && (path == @repository.root || path.start_with?(@repository.root + File::SEPARATOR))
              raise Error, "Unknown protected Full package #{name}"
            end
            package = @repository.packages.find { |item| item["path"] == path } || {"name" => name, "path" => path}
            target = definition.fetch("target")
            options = @options.merge(package_dir: path, target: target, module: definition["module"])
            description = describe(options, package)
            if preflight && package["javascript"]
              scope = javascript_scope(package, options)
              scope.select!
              scope.verify_local_installation!
            end
            [package.merge("target" => target, "module" => definition["module"], "protected_id" => definition.fetch("id")),
             description.merge(group: definition.fetch("id"))]
          end.transpose.then { |packages, entries| [packages || [], entries || []] }
        end

        def resume_run
          if %i[affected failed issue files package_dir list plan module filter config_path].any? { |key| @options[key] }
            raise Error, "--resume preserves the saved selection. Remove the other selection."
          end
          require_relative "../molecules/resume_selection"
          selection = Molecules::ResumeSelection.new(@repository, @options)
          packages, restored_options = selection.reconcile
          packages.each do |package|
            paths = package["selectors"]
            describe(@options.merge(restored_options.transform_keys(&:to_sym))
              .merge(package.slice("target", "module").transform_keys(&:to_sym))
              .merge(package_dir: package.fetch("path"), files: paths, native_cases: package["native_cases"]), package)
          end
          source_lineage = selection.source.summary["lineage"] || {}
          lineage = {kind: "resume", run: selection.source.identity, base: source_lineage["base"], deferred: source_lineage["deferred"]}
          suite = @repository.suite_config&.fetch("test_suite") || {}
          suite = suite.merge("test_options" => (suite["test_options"] || {}).merge(restored_options))
          run_suite(suite, packages, restored_options.fetch("target"), lineage: lineage)
        end

        def check_affected
          if %i[failed issue files target package_dir list module filter].any? { |key| @options[key] }
            raise Error, "--affected selects the full affected Fast scope. Remove the other selection."
          end
          require_relative "../molecules/package_impact"
          impact = Molecules::PackageImpact.new(@repository, requested_base: @options[:base])
          ready, deferred = impact.packages.partition { |package| package["fast"] != false }
          deferred = deferred.map do |package|
            {package: package.fetch("name"), target: package.fetch("fast_skip_target", "feat"),
             reason: package.fetch("fast_skip_reason")}
          end
          entries = ready.map do |package|
            request = @options.merge(package_dir: package.fetch("path"), target: "fast", with_deferred: true)
            description = describe(request, package)
            description.fetch(:deferred).each do |target|
              deferred << target.merge(package: package.fetch("name"))
            end
            description.merge(reasons: package.fetch("reasons"))
          end
          details = {base: impact.git.base, changes: impact.changes, deferred: deferred, removed_packages: impact.removed_packages}
          if @options[:plan]
            if (planner = @repository.javascript.affected_diagnostics)
              require_relative "../molecules/affected_diagnostics"
              details[:project_diagnostics] = Molecules::AffectedDiagnostics.new(@repository.root, planner).call(impact.git.base)
            end
            reusable = affected_reuse(impact.git.base, ready)
            entries.each do |description|
              receipt = reusable[description.fetch(:path)]
              description[:resume_available] = receipt if receipt
              description[:execution] = (description[:files] == []) ? "no Fast files" : "fresh Fast"
            end
            return write_plan(entries, impact.excluded, details: details)
          end
          if ready.empty?
            raise Error, "No runnable affected Fast checks. Use --affected --plan to inspect the scope."
          end

          suite = @repository.suite_config&.fetch("test_suite") || {}
          lineage = details.merge(kind: "affected")
          verify_javascript_installations(ready)
          run_suite(suite, ready, "fast", lineage: lineage)
        end

        def affected_reuse(base, packages)
          report_root = @options[:report_dir] || File.join(@repository.root, ".ace-local/test/reports")
          storage = Molecules::ReportStorage.new(base_dir: report_root)
          prior = storage.saved_summaries.select do |item|
            item["target"] == "fast" && item.dig("lineage", "base") == base && item["repository"] == @repository.root &&
              item["phase"] != "running" && Array(item["groups"]).map { |group| group.fetch("path") }.sort == packages.map { |group| group.fetch("path") }.sort
          end.max_by { |item| item["timestamp"].to_s }
          return {} unless prior

          require_relative "../molecules/resume_selection"
          selection = Molecules::ResumeSelection.new(@repository, @options.merge(resume: prior.fetch("execution_id")))
          groups, = selection.reconcile
          groups.select { |group| group.key?("reuse") }.to_h { |group| [group.fetch("path"), prior.fetch("execution_id")] }
        rescue Error, KeyError
          {}
        end

        def repeat_failures
          if %i[files list plan module filter].any? { |key| @options[key] }
            raise Error, "--failed cannot be combined with another selection"
          end
          if @options[:issue] && !@options[:issue].match?(/\AF\d+\z/)
            raise Error, "Use an issue ID such as F01 from the saved report"
          end
          require_relative "../molecules/failed_selection"
          selection = Molecules::FailedSelection.new(@repository, @options)
          requests = selection.requests
          requests.each do |request|
            begin
              describe(@options.merge(request))
            rescue Error => e
              raise if request[:native_cases] || request[:target] == request[:original_target]

              original = request.fetch(:original_target)
              raise Error, "#{e.message}. Repeat the original #{original.inspect} target explicitly."
            end
          end
          source = selection.source
          lineage = {run: source.identity, issue: @options[:issue]}
          if source.suite?
            return repeat_suite(requests, lineage, source)
          end

          request = requests.fetch(0)
          @options.merge!(request, repository_root: @repository.root,
            lineage: lineage.merge(entry_id: request[:source_entry], package_run: request[:source_package_run]))
          return run_javascript if request[:native_cases]

          nil
        end

        def repository_for_package(path)
          if path && path != @repository.root && !path.start_with?(@repository.root + File::SEPARATOR)
            Molecules::RepositoryScope.new(path).root
          else
            @repository.root
          end
        end

        def repeat_suite(requests, lineage, source)
          require "digest"
          suite = @repository.suite_config&.fetch("test_suite") || {}
          policy = Models::EnvironmentPolicy.from_config(suite["environment"])
          fingerprint = Digest::SHA256.hexdigest(policy.channel_payload)
          unless source.summary["fixture_policy"] == fingerprint
            raise Error, "Suite fixture policy changed since run #{source.identity}. Request a new explicit scope."
          end
          packages = requests.map do |request|
            path = request.fetch(:package_dir)
            javascript = request[:native_cases] && @repository.javascript.find(path)
            if request[:native_cases]
              raise Error, "The original JavaScript package is no longer declared" unless javascript

              require_relative "javascript_test_run"
              options = @options.merge(request)
              JavaScriptTestRun.new(javascript_scope(javascript, options), @repository, options).preflight(suite_environment: policy)
            end
            owner = javascript ? javascript.fetch("name") : replay_owner(source, request, path)
            {"name" => owner, "path" => path,
             "javascript" => !javascript.nil?, "native_cases" => request[:native_cases],
             "selectors" => request.fetch(:files), "seed" => request[:seed],
             "lineage" => lineage.merge(entry_id: request[:source_entry], package_run: request[:source_package_run])}
          end

          run_suite(suite, packages, requests.first.fetch(:target), lineage: lineage)
        end

        def replay_owner(source, request, path)
          prior = source.summary.fetch("results").find { |entry| entry["entry_id"] == request[:source_entry] }
          owners = @repository.packages.select { |entry| entry.fetch("path") == path }.map { |entry| entry.fetch("name") }.uniq
          return prior["package"] if prior && owners.include?(prior["package"])
          return File.basename(path) if owners.empty?
          raise Error, "Ambiguous suite owner for #{path}. Select the current package explicitly." unless owners.one?

          owners.first
        end

        def informational?
          @options[:list] || @options[:plan]
        end

        def bind_file_owner
          return if @options[:package_dir] || !@options[:files]

          files = @options[:files].map do |arg|
            selector = Atoms::LineNumberResolver.parse_file_with_line(arg)
            selector.merge(file: File.expand_path(selector.fetch(:file)))
          end
          owners = files.map { |selector| @repository.owner_of(selector.fetch(:file)) }.uniq
          raise Error, "Specify files from one package per request" unless owners.one?

          @options[:package_dir] = owners.first
          @options[:files] = files.map do |selector|
            file = selector.fetch(:file)
            selector[:line] ? "#{file}:#{selector[:line]}" : file
          end
        end

        def reject_excluded_package
          return if @options[:list] || (@options[:target] && @options[:target] != "fast")

          denied = @repository.exclusions.find { |entry| entry.fetch(:path) == @options[:package_dir] }
          return unless denied

          raise Error, "No Fast tests for #{denied[:name]} (#{denied[:reason]}). Request #{denied[:target]} explicitly."
        end

        def inspect_or_run_suite
          excluded = @repository.exclusions
          if @options[:list]
            entries = @repository.packages.map { |package| describe(@options.merge(package_dir: package.fetch("path")), package) }
            return write_plan(entries, excluded)
          end

          packages = @repository.packages.reject { |package| package["fast"] == false }
          if @options[:module]
            packages = packages.select do |package|
              description = describe(@options.merge(package_dir: package.fetch("path"), list: true), package)
              description.fetch(:modules).include?(@options[:module].to_sym)
            end
            raise Error, "Unknown Fast module #{@options[:module].inspect}" if packages.empty?
          end
          entries = packages.map { |package| describe(@options.merge(package_dir: package.fetch("path")), package) }
          return write_plan(entries, excluded) if @options[:plan]
          raise Error, "No Fast packages selected" if packages.empty?

          verify_javascript_installations(packages)
          run_suite(@repository.suite_config&.fetch("test_suite") || {}, packages, "fast")
        end

        def verify_javascript_installations(packages, target = "fast")
          packages.select { |package| package["javascript"] }.each do |package|
            scope = javascript_scope(package, @options.merge(package_dir: package.fetch("path"), target: target))
            scope.select!
            scope.verify_local_installation!
          end
        end

        def standalone_javascript?
          !@repository.suite_config && @repository.packages.one? && @repository.javascript.find(@repository.root)
        end

        def run_named_module
          name = @options.fetch(:module).to_sym
          target = @options.fetch(:target)
          packages = @repository.packages.select do |entry|
            if entry["javascript"]
              policy = entry["policy"] || {}
              policy.fetch(:modules, {}).key?(name) && policy.fetch(:targets, {}).key?(target.to_sym)
            else
              inventory = describe(@options.merge(package_dir: entry.fetch("path"), list: true, module: nil, target: nil), entry)
              inventory.fetch(:modules).include?(name) && inventory.fetch(:targets).map(&:to_s).include?(target)
            end
          end
          # A standalone Ruby root can coexist with nested npm workspaces.
          if packages.empty? && !@repository.suite_config && !@repository.javascript.find(@repository.root) &&
              File.directory?(File.join(@repository.root, "test"))
            packages << {"name" => File.basename(@repository.root), "path" => @repository.root}
          end
          raise Error, "Unknown module #{name} in target #{target.inspect}" if packages.empty?

          entries = packages.map { |package| describe(@options.merge(package_dir: package.fetch("path")), package) }
          return write_plan(entries, []) if informational?
          if packages.one?
            @options[:package_dir] = packages.first.fetch("path")
            @options[:repository_root] = @repository.root
            return packages.first["javascript"] ? run_javascript : nil
          end

          verify_javascript_installations(packages, target)
          run_suite(@repository.suite_config&.fetch("test_suite") || {}, packages, target)
        end

        def run_global_target(scopes)
          available = @repository.javascript.packages.to_h { |entry| [entry.fetch("name"), entry] }
          packages, entries = scopes.map do |name, target|
            package = available.fetch(name.to_s) { raise Error, "Unknown package #{name} in the global #{@options[:target]} target" }
            options = @options.merge(package_dir: package.fetch("path"), target: target)
            entry = describe(options, package)
            javascript_scope(package, options).tap(&:select!).verify_local_installation! unless informational?
            [package.merge("target" => target), entry]
          end.transpose
          return write_plan(entries, [], details: {target: @options[:target]}) if informational?

          run_suite(@repository.suite_config&.fetch("test_suite") || {}, packages, @options[:target])
        end

        def run_suite(suite, packages, target, lineage: nil)
          require_relative "../suite"
          provided = WORKER_OPTIONS & @options.fetch(:explicit_options)
          worker_options = (suite["test_options"] || {}).merge(@options.slice(*provided).transform_keys(&:to_s))
          %w[config_path report_dir].each do |key|
            worker_options[key] = File.expand_path(worker_options[key], @repository.root) if worker_options[key]
          end
          quiet_output = %w[compact json].include?(@options[:format])
          parallel = suite.fetch("max_parallel", 1)
          limit = suite.fetch("max_workers", parallel)
          unless [parallel, limit].all? { |count| count.is_a?(Integer) && count.positive? }
            raise Error, "Suite worker limits must be positive integers"
          end
          if @options[:explicit_options].include?(:timeout)
            seconds = @options[:timeout]
            if suite["timeout"] && !(suite["timeout"].is_a?(Numeric) && suite["timeout"].positive?)
              raise Error, "Suite timeout must be a positive number of seconds"
            end

            # A local request may tighten the configured package deadline.
            suite = suite.merge("timeout" => [seconds, suite["timeout"]].compact.min)
          end
          # --parallel permits concurrent packages only within declared limits.
          parallel = 1 if @options[:parallel] == false
          suite = suite.merge("packages" => packages, "max_parallel" => [parallel, limit].min,
            "compact" => quiet_output, "output_format" => @options[:format], "lineage" => lineage,
            "known_packages" => @repository.packages,
            "test_options" => worker_options.merge("target" => target))
          Dir.chdir(@repository.root) { Suite.run("test_suite" => suite) }
        end

        def describe(options, package = nil)
          path = options[:package_dir] || Dir.pwd
          options = options.merge(package_dir: path)
          entry = @repository.javascript.find(path)
          description = if entry
            javascript_scope(entry, options).describe(list: options[:list])
          else
            TestOrchestrator.new(options).describe_scope(list: options[:list], with_deferred: options[:with_deferred])
          end
          package ||= entry
          description.merge(path: path, package: package ? package.fetch("name") : File.basename(path))
        end

        def javascript_scope(entry, options)
          require_relative "../molecules/javascript_scope"
          Molecules::JavaScriptScope.new(@repository, entry, options)
        end

        def run_javascript
          require_relative "javascript_test_run"
          entry = @repository.javascript.find(@options[:package_dir])
          raise Error, "The original JavaScript package is no longer declared" unless entry

          JavaScriptTestRun.new(javascript_scope(entry, @options), @repository, @options).run
        end

        def write_plan(entries, excluded, details: {})
          limit = @repository.suite_config&.dig("test_suite", "max_parallel") || 1
          worker_limit = @repository.suite_config&.dig("test_suite", "max_workers") || limit
          limit = 1 if @options[:parallel] == false
          data = {executed: false, repository: @repository.root, packages: entries,
            max_parallel: @options[:package_dir] ? 1 : [limit, worker_limit].min, max_workers: worker_limit,
            excluded: excluded}.merge(details)
          if @options.fetch(:save_reports, true)
            base = File.expand_path(@options[:report_dir] || ".ace-local/test/reports", @repository.root)
            directory = Molecules::ReportStorage.new(base_dir: File.join(base, "plans")).reserve
            path = File.join(directory, "selection.json")
            File.open(path, "wx", 0o600) { |file| file.write(JSON.pretty_generate(data)) }
          end
          if @options[:format] == "json"
            puts JSON.generate(data.merge(saved: !path.nil?, report: path).compact)
            return 0
          end

          exclusions = details.key?(:base) ? "excluded paths" : "Fast exclusions"
          heading = "#{@options[:list] ? "Inventory" : "Plan"} #{entries.size} packages, #{excluded.size} #{exclusions}"
          heading += " | report saving disabled" unless path
          require_relative "../formatters/compact_output"
          $stdout.write(Formatters::CompactOutput.message(heading, report: path, success: true))
          0
        end
      end
    end
  end
end
