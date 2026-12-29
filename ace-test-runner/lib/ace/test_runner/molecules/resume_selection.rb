# frozen_string_literal: true

require "time"
require "digest"
require_relative "saved_run"
require_relative "input_snapshot"

module Ace
  module TestRunner
    module Molecules
      class ResumeSelection
        attr_reader :source

        def initialize(repository, options)
          @repository = repository
          @options = options
          report_root = options[:report_dir] || File.join(repository.root, ".ace-local/test/reports")
          @storage = ReportStorage.new(base_dir: report_root)
          @source = SavedRun.new(@storage, options.fetch(:resume))
        end

        def reconcile
          summary = source.resume_summary(@repository.root)
          unless summary["repository"] == @repository.root && summary["groups"].is_a?(Array) && summary["request"].is_a?(Hash)
            raise Error, "Run #{source.identity} has no resumable request for this checkout"
          end
          if summary["phase"] == "running" && running_process?(summary["owner_pid"])
            raise Error, "Run #{source.identity} is still active. Resume its report after execution stops."
          end
          verify_baseline!(summary)

          original = summary.fetch("target")
          target = @options[:target] || "fast"
          unless target == original
            raise Error, "Resume run #{source.identity} with the original #{original.inspect} target explicitly"
          end
          request = summary.fetch("request").merge("target" => original)
          if @options[:seed]
            request["seed"] = @options[:seed]
          end

          suite = @repository.suite_config&.fetch("test_suite") || {}
          policy = Models::EnvironmentPolicy.from_config(suite["environment"])
          fingerprint = Digest::SHA256.hexdigest(policy.channel_payload)
          policy_compatible = fingerprint == summary["fixture_policy"]
          snapshot = InputSnapshot.new(@repository.root, @repository.packages)
          newer = later_summaries(summary)
          results = summary.fetch("results").to_h { |record| [record.fetch("entry_id"), record] }
          groups = summary.fetch("groups").map do |group|
            check_scope!(group)
            current = snapshot.fingerprint(group, request.merge(group.slice("target", "module")), policy)
            previous = results[group.fetch("entry_id")]
            package = group.slice(*InputSnapshot::GROUP_KEYS, "seed", "slot", "target", "module")
            reason = if !snapshot.reusable?(group)
              "current checkout must be clean to reuse this group"
            elsif policy_compatible
              reuse_decision(group, previous, current, newer)
            else
              "suite fixture policy changed"
            end
            package["resume_reason"] = reason || "matching completed execution"
            unless reason
              package["reuse"] = previous
              package["reuse_fingerprint"] = current
            end
            package
          end
          raise Error, "Saved request has no test groups" if groups.empty?

          [groups, request]
        end

        private

        def verify_baseline!(summary)
          lineage = summary["lineage"] || {}
          return unless lineage["base"]

          base = lineage.fetch("base")
          impact = PackageImpact.new(@repository, requested_base: base)
          saved_paths = summary.fetch("groups").map { |group| group.fetch("path") }
          extra = impact.packages.reject { |package| package["fast"] == false || saved_paths.include?(package.fetch("path")) }
          raise Error, "Additional Fast obligations depend on the saved base. Start a new --affected --base #{base} plan." if extra.any?
        end

        def running_process?(pid)
          return false unless pid.is_a?(Integer) && pid.positive?

          Process.kill(0, pid)
          true
        rescue Errno::ESRCH
          false
        rescue Errno::EPERM
          true
        end

        def check_scope!(group)
          path = group.fetch("path")
          unless File.directory?(path) && File.realpath(path) == path &&
              (path == @repository.root || path.start_with?(@repository.root + File::SEPARATOR))
            raise Error, "Saved package #{path} is no longer in this checkout"
          end
          if @repository.packages.any? && !@repository.packages.any? { |package| package["path"] == path }
            raise Error, "Saved package #{path} is no longer declared"
          end
        end

        def later_summaries(summary)
          start = Time.iso8601(summary.fetch("timestamp"))
          @storage.saved_summaries.map { |item| SavedRun.expand_resume(item) }.select do |item|
            next false unless item["repository"] == @repository.root && item["timestamp"]

            Time.iso8601(item["timestamp"]) > start
          rescue ArgumentError
            false
          end
        end

        def reuse_decision(group, previous, current, newer)
          return "previous group is pending or failed" unless previous && previous["success"]
          return "group input fingerprint changed or is unavailable" unless current && group["fingerprint"] == current
          return "a newer attempt contradicted the saved result" if later_failure?(group, current, newer)

          child = source.suite? ? source.child(previous) : source
          entry = previous["proof_entry_id"] || group.fetch("entry_id")
          _path, _entry, report = child.package_report(@repository.root, entry: entry)
          "saved execution did not pass" unless report.dig("result", "exit_code") == 0
        rescue Error
          "saved completion could not be verified"
        end

        def later_failure?(group, current, newer)
          newer.any? do |attempt|
            other = Array(attempt["groups"]).find { |entry| entry["slot"] == group["slot"] }
            next false unless other && (!other["fingerprint"] || other["fingerprint"] == current)

            result = Array(attempt["results"]).find { |entry| entry["entry_id"] == other["entry_id"] }
            result && result["state"] != "pending" && result["success"] != true
          end
        end
      end
    end
  end
end
