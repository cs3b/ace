# frozen_string_literal: true

require "json"
require "fileutils"
require "securerandom"

module Ace
  module Wake
    # The sole persisted wake owner. Locks are kernel-backed, not PID leases.
    class ActorStore
      attr_reader :directory, :path, :actor, :cwd

      def initialize(actor:, cwd: Dir.pwd)
        raise ArgumentError, "Invalid actor name" unless /\A[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}\z/.match?(actor)
        @actor, @cwd = actor, File.realpath(cwd)
        @directory = File.join(@cwd, ".ace-local", "wake", actor)
        @path = File.join(@directory, "state.json")
      end

      def transaction
        prepare
        locked("state.lock") { yield read }
      end

      def runner
        prepare
        locked("runner.lock", nonblock: true) { yield }
      end

      def read
        current = cwd
        %W[.ace-local wake #{actor}].each do |part|
          current = File.join(current, part)
          begin
            validate_directory!(File.lstat(current), part)
          rescue Errno::ENOENT
            return nil
          end
        end
        return nil unless File.exist?(path)
        File.open(path, File::RDONLY | File::NOFOLLOW) do |file|
          raise ArgumentError, "Unsafe actor state permissions" unless private_file?(file.stat)
          raise ArgumentError, "Actor state exceeds 16 MiB" if file.stat.size > 16 * 1024 * 1024
          data = JSON.parse(file.read)
          raise ArgumentError, "Actor state belongs to another project or actor" unless
            data["schema"] == "ace.wake.actor/v1" && data["actor"] == actor && data["cwd"] == cwd
          data
        end
      end

      def write(data)
        raise ArgumentError, "Actor state owner mismatch" unless data["actor"] == actor && data["cwd"] == cwd
        serialized = JSON.generate(data) + "\n"
        raise ArgumentError, "Actor state exceeds 16 MiB; remove obsolete subscriptions or detach retired targets" if serialized.bytesize > 16 * 1024 * 1024
        temp = File.join(directory, ".state-#{SecureRandom.hex(8)}")
        File.open(temp, File::WRONLY | File::CREAT | File::EXCL, 0o600) do |file|
          file.write(serialized)
          file.flush
          file.fsync
        end
        File.rename(temp, path)
        File.open(directory, File::RDONLY, &:fsync)
      ensure
        File.unlink(temp) if temp && File.exist?(temp)
      end

      private

      def prepare
        current = cwd
        %W[.ace-local wake #{actor}].each do |part|
          current = File.join(current, part)
          begin
            Dir.mkdir(current, 0o700)
          rescue Errno::EEXIST
            validate_directory!(File.lstat(current), part)
          end
          next if part == ".ace-local"
          stat = File.stat(current)
          raise ArgumentError, "Unsafe actor directory permissions" unless stat.uid == Process.uid && (stat.mode & 0o077).zero?
        end
      end

      def private_file?(stat)
        stat.file? && stat.uid == Process.uid && (stat.mode & 0o077).zero?
      end

      def validate_directory!(stat, part)
        raise ArgumentError, "Actor path must not traverse symlinks" unless stat.directory? && !stat.symlink?
        return if part == ".ace-local"
        raise ArgumentError, "Unsafe actor directory permissions" unless stat.uid == Process.uid && (stat.mode & 0o077).zero?
      end

      def locked(name, nonblock: false)
        File.open(File.join(directory, name), File::RDWR | File::CREAT | File::NOFOLLOW, 0o600) do |file|
          raise ArgumentError, "Unsafe actor lock permissions" unless private_file?(file.stat)
          mode = File::LOCK_EX | (nonblock ? File::LOCK_NB : 0)
          raise ArgumentError, "Actor already has a foreground runner; inspect ace-watch status" unless file.flock(mode)
          yield
        ensure
          file.flock(File::LOCK_UN)
        end
      end
    end
  end
end
