# frozen_string_literal: true

require "digest"
require "json"
require "socket"
require "timeout"
require_relative "git_changes"
require_relative "saved_run"

module Ace
  module TestRunner
    module Molecules
      # The root-owned controller retains admission and the terminal process
      # verdict. The test runner verifies each child before seeking its ack.
      class ProtectedFull
        JOB_ENV = "ACE_TEST_FULL_JOB"
        SOCKET_ENV = "ACE_TEST_FULL_SOCKET_FD"
        ACK_SECONDS = 10
        attr_reader :job_id, :environment

        def initialize(repository, declarations)
          @repository = repository
          @channel = controller_socket
          unless Ace::Support::Cli::Toolchain.installed?
            raise Error, "Protected Full requires the installed ACE toolchain"
          end
          Ace::Support::Cli::Toolchain.verify_loaded!
          source = read_job
          @digest = Digest::SHA256.hexdigest(source)
          @job = JSON.parse(source)
          unless @job.is_a?(Hash) && @job["version"] == 1 && @job["id"].is_a?(String) &&
              @job["id"].match?(/\A[\w.-]{1,128}\z/) && @job["repository"] == repository.root &&
              @job["groups"].is_a?(Array)
            raise Error, "Protected Full job does not match this repository"
          end
          @job_id = @job.fetch("id")
          verify_source!
          @environment = @job.fetch("environment", {})
          Models::EnvironmentPolicy.from_config(@environment)
          @requirements = @job.fetch("groups")
          verify_groups!(declarations)
          @storage = ReportStorage.new(base_dir: File.join(repository.root, ".ace-local/test/reports"))
          @sequence = 0
        rescue JSON::ParserError, KeyError, TypeError
          close
          raise Error, "Invalid protected Full job declaration"
        rescue Error
          close
          raise
        end

        def begin_run
          verify_source!
          acknowledge!("beforeRun", {head: @job.fetch("head"), groups: @requirements.size})
        end

        def checkpoint(package, status)
          record = status.fetch(:results)
          code = status.fetch(:verdict)
          actual = verify_group!(package, record, code) if [0, 1].include?(code)
          verify_source!
          acknowledge!("checkpoint", {
            group: package.fetch("protected_id"), verdict: code, execution_id: record[:execution_id],
            inventory: actual
          })
          status
        rescue Error, SystemCallError, TypeError, KeyError => e
          result = record.merge(success: false, exit_code: 2, error: e.message)
          status.merge(success: false, verdict: 2, results: result)
        end

        def close
          @channel&.close unless @channel&.closed?
        end

        private

        def controller_socket
          descriptor = ENV[SOCKET_ENV]
          unless descriptor&.match?(/\A[1-9]\d{0,6}\z/) && descriptor.to_i >= 3 && ENV[JOB_ENV]
            raise Error, "Full requires a protected controller socket and read-only job"
          end
          socket = Socket.for_fd(Integer(descriptor, 10))
          socket.close_on_exec = true
          if defined?(Socket::SO_PEERCRED)
            _pid, uid, _gid = socket.getsockopt(Socket::SOL_SOCKET, Socket::SO_PEERCRED).data.unpack("iII")
          else
            uid, = socket.getpeereid
          end
          unless socket.local_address.unix? && socket.getsockopt(Socket::SOL_SOCKET, Socket::SO_TYPE).int == Socket::SOCK_STREAM && uid == 0
            raise Error, "Full requires a protected Unix controller peer"
          end
          socket
        rescue SystemCallError, IOError, NotImplementedError
          raise Error, "Protected Full controller socket is unavailable"
        end

        def read_job
          path = ENV.fetch(JOB_ENV)
          before = File.lstat(path)
          File.open(path, "rb") do |file|
            stat = file.stat
            unless !before.symlink? && stat.file? && stat.uid.zero? && (stat.mode & 0o222).zero? &&
                stat.ino == before.ino && stat.dev == before.dev && stat.size <= 16 * 1024 * 1024
              raise Error, "Full requires a read-only controller-owned job"
            end
            file.read
          end
        rescue SystemCallError
          raise Error, "Protected Full job is unavailable"
        end

        def verify_source!
          expected = @job.fetch("head")
          actual, _stderr, head = Open3.capture3(GitChanges::GIT_ENV, "git", "-C", @repository.root, "rev-parse", "HEAD")
          dirty, _stderr, status = Open3.capture3(GitChanges::GIT_ENV, "git", "-C", @repository.root,
            "status", "--porcelain", "--untracked-files=normal")
          unless head.success? && status.success? && dirty.empty? && expected == actual.strip
            raise Error, "Protected Full checkout differs from the clean pinned revision"
          end
        end

        def verify_groups!(declarations)
          keys = %w[id package target module]
          identity = @requirements.map do |group|
            if group.is_a?(Hash) && (group.keys - keys - %w[cases operations prerequisites phases]).any?
              raise Error, "Protected Full requires fresh group execution and rejects external proofs"
            end
            unless group.is_a?(Hash) && group["cases"].is_a?(Array) && group.fetch("operations", []).is_a?(Array) &&
                group.fetch("prerequisites", []).is_a?(Array) && (group["cases"].any? || group.fetch("operations", []).any?)
              raise Error, "Protected Full group has no required inventory"
            end
            verify_phase_declaration!(group) if group.key?("phases")
            group.slice(*keys)
          end
          if identity != declarations.map { |group| group.slice(*keys) }
            raise Error, "Protected Full job groups differ from the pinned declaration"
          end
        end

        def verify_phase_declaration!(group)
          phases = group.fetch("phases")
          cases = group.fetch("cases")
          unless phases.is_a?(Array) && phases.any? && phases.uniq == phases &&
              phases.all? { |name| name.is_a?(String) && name.match?(/\A[a-z][a-z0-9-]*\z/) } &&
              cases.all? { |item| item.is_a?(Hash) && phases.include?(item["phase"]) && item["engine_id"].is_a?(String) } &&
              cases.map { |item| item["phase"] }.uniq.sort == phases.sort
            raise Error, "Protected Full case phases have no independent inventory"
          end
        end

        def acknowledge!(event, details)
          @sequence += 1
          request = {event: event, job: job_id, sequence: @sequence, digest: @digest}.merge(details)
          response = Timeout.timeout(ACK_SECONDS) do
            @channel.write(JSON.generate(request) + "\n")
            line = @channel.gets(8192)
            JSON.parse(line) if line&.end_with?("\n")
          end
          required = request.slice(:event, :job, :sequence, :digest).transform_keys(&:to_s).merge("accepted" => true)
          unless response.is_a?(Hash) && required.all? { |key, value| response[key] == value }
            raise Error, "Protected controller acknowledgement unavailable for #{event}"
          end
        rescue Timeout::Error, IOError, SystemCallError, JSON::ParserError
          raise Error, "Protected controller acknowledgement unavailable for #{event}"
        end

        def verify_group!(package, record, code)
          requirement = @requirements.find { |group| group["id"] == package.fetch("protected_id") }
          run = SavedRun.new(@storage, record.fetch(:execution_id))
          _path, _entry, report = run.package_report(@repository.root, entry: package.fetch("entry_id"))
          unless run.directory == record.fetch(:report_dir) && report.dig("configuration", "target") == package.fetch("target")
            raise Error, "Protected Full observed a foreign group report"
          end
          cases = report.fetch("result").fetch("cases")
          prerequisites = Array(report.dig("metadata", "completed_groups")).flat_map do |group|
            Array(group["prerequisites"]).map { |item| item.merge("engine" => "playwright") }
          end
          operations = report.fetch("result").fetch("operations", [])
          observations = if requirement["phases"]
            verified_phases!(report, requirement, cases, code)
          else
            compare_identity!(cases, requirement.fetch("cases"))
            nil
          end
          compare_identity!(prerequisites, requirement.fetch("prerequisites", []))
          unless operations.map { |op| op.fetch("name") }.tally == requirement.fetch("operations", []).tally
            raise Error, "Protected Full operation inventory disagrees with the job"
          end
          totals = {cases: cases.size, prerequisites: prerequisites.size, operations: operations.size,
           skips: cases.count { |item| %w[skipped todo].include?(item["status"]) },
           retries: cases.sum { |item| item.fetch("retries", 0) }}
          totals[:phases] = observations if observations
          totals
        end

        def verified_phases!(report, requirement, cases, code)
          names = requirement.fetch("phases")
          declared = Array(report.dig("metadata", "groups")).filter_map { |group| group["case_receipt"] }
          observed = Array(report.dig("metadata", "completed_groups")).flat_map { |group| Array(group["native_phases"]) }
          finished = observed.map { |phase| phase.fetch("name") }
          unless declared == [names] && finished.any? && names.take(finished.size) == finished &&
              (code == 1 || finished == names)
            raise Error, "Protected Full case phase inventory disagrees with the job"
          end
          observed.each_with_index do |phase, index|
            verdict = code == 1 && index == observed.size - 1 ? 1 : 0
            if phase.fetch("verdict") != verdict
              raise Error, "Protected Full case phase verdict disagrees with the observed exit"
            end
          end
          compare_identity!(cases, requirement.fetch("cases").select { |test| finished.include?(test.fetch("phase")) })
          {completed: finished, pending: names.drop(finished.size)}
        end

        def compare_identity!(actual, expected)
          observed = actual.map { |item| case_identity(item) }.tally
          required = expected.map { |item| case_identity(item) }.tally
          raise Error, "Protected Full case inventory disagrees with the job" unless observed == required
        end

        def case_identity(item)
          file = item.fetch("file")
          absolute = File.expand_path(file, @repository.root)
          unless absolute.start_with?(@repository.root + File::SEPARATOR)
            raise Error, "Protected Full case file is outside the pinned checkout"
          end
          skip = item["status"] if %w[skipped todo].include?(item["status"])
          identity = [item.fetch("engine", "ruby"), absolute.delete_prefix(@repository.root + File::SEPARATOR), item["project"],
           item["class_name"], item.fetch("suite_path", []), item.fetch("name"), item["parameter_row"], item.fetch("occurrence", 1), skip]
          return identity unless item["phase"]

          identity + [item.fetch("phase"), item.fetch("engine_id"), item.fetch("environment")]
        end
      end
    end
  end
end
