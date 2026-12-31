# frozen_string_literal: true

require "open3"

module Ace
  module TestRunner
    module Molecules
      # Reads only local Git state, including edits that are outside the index.
      class GitChanges
        GIT_ENV = {"GIT_DIR" => nil, "GIT_WORK_TREE" => nil, "GIT_INDEX_FILE" => nil,
          "GIT_NO_LAZY_FETCH" => "1", "GIT_OPTIONAL_LOCKS" => "0"}.freeze

        attr_reader :base

        def self.current_paths(root)
          output, _error, status = Open3.capture3(GIT_ENV, "git", "-C", root,
            "ls-files", "-z", "--cached", "--others", "--exclude-standard")
          raise Error, "Cannot verify the current source inventory" unless status.success?

          output.split("\0").uniq.sort
        end

        def self.clean?(root)
          output, _error, status = Open3.capture3(GIT_ENV, "git", "-C", root,
            "status", "--porcelain=v1", "--untracked-files=normal", "--ignore-submodules=none")
          status.success? && output.empty?
        end

        def self.gitlinks(root)
          output, _error, status = Open3.capture3(GIT_ENV, "git", "-C", root, "ls-files", "-z", "--stage")
          raise Error, "Cannot verify tracked submodule pins" unless status.success?

          output.split("\0").filter_map do |entry|
            metadata, path = entry.split("\t", 2)
            mode, digest, stage = metadata.split(" ")
            next unless mode == "160000"
            raise Error, "Unmerged Git submodule #{path}" unless stage == "0"

            [path, digest]
          end.to_h
        end

        def initialize(root, requested_base: nil)
          @root = root
          @base = resolve_base(requested_base)
        end

        def entries
          changes = diff_entries(base) + diff_entries("--cached", base) + diff_entries
          untracked = git!("ls-files", "-z", "--others", "--exclude-standard").split("\0")
          (changes + untracked.map { |path| {status: "?", path: path} }).uniq
        end

        def diff_entries(*arguments)
          options = %w[diff --no-ext-diff --no-textconv --find-renames --name-status -z]
          fields = git!(*options, *arguments, "--").split("\0")
          changes = []
          until fields.empty?
            status = fields.shift
            first = fields.shift
            unless %w[A C D M R T].include?(status[0]) && first
              raise Error, "Cannot plan tests for unmerged or unreadable Git status: #{status} #{first}"
            end
            case status[0]
            when "R", "C"
              changes << {status: status, old_path: first, path: fields.shift}
            when "D"
              changes << {status: status, old_path: first}
            else
              changes << {status: status, path: first}
            end
          end
          changes
        end

        private :diff_entries

        def read_base(path)
          output, _error, status = git("show", "#{base}:#{path}")
          status.success? ? output : nil
        end

        def base_paths(*paths)
          git!("ls-tree", "-r", "--name-only", "-z", base, "--", *paths).split("\0")
        end

        private

        def resolve_base(requested)
          if requested
            unless requested.match?(/\A[0-9a-f]{4,64}\z/)
              raise Error, "Use --base with a local commit SHA"
            end
            git!("rev-parse", "--verify", "--end-of-options", "#{requested}^{commit}").strip
          else
            output, _error, status = git("merge-base", "HEAD", "refs/remotes/origin/main")
            unless status.success?
              raise Error, "Local origin/main has no merge base with HEAD. Supply --base with a known local commit."
            end
            output.strip
          end
        end

        def git!(*arguments)
          output, error, status = git(*arguments)
          raise Error, "Cannot inspect local Git #{arguments.first}: #{error.lines.first.to_s.strip}" unless status.success?

          output
        end

        def git(*arguments)
          Open3.capture3(GIT_ENV, "git", "-C", @root, *arguments)
        rescue Errno::ENOENT
          raise Error, "Git is required for --affected"
        end
      end
    end
  end
end
