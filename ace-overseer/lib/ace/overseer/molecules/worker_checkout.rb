# frozen_string_literal: true

require "open3"
require "fileutils"

module Ace::Overseer::Molecules
  # Only the canonical repository supplies objects. Never run host Git
  # against metadata that a previous sandbox has been able to modify.
  class WorkerCheckout
    ENVIRONMENT = {"PATH" => "/usr/bin", "HOME" => "/nonexistent", "GIT_CONFIG_GLOBAL" => "/dev/null",
      "GIT_CONFIG_NOSYSTEM" => "1", "GIT_TERMINAL_PROMPT" => "0", "GIT_NO_REPLACE_OBJECTS" => "1",
      "GIT_ALLOW_PROTOCOL" => "file"}.freeze

    def initialize(root:, worktree:)
      @root, @worktree = root, worktree
    end

    def identity
      pointer = File.join(@worktree, ".git")
      refuse! unless File.realpath(pointer) == pointer && File.stat(pointer).nlink == 1
      link = File.read(pointer, 4096).chomp
      entry = link.delete_prefix("gitdir: ")
      refuse! unless link == "gitdir: #{entry}" && File.dirname(entry) == File.join(@root, ".git/worktrees") &&
        File.realpath(entry) == entry && File.read(File.join(entry, "gitdir"), 4096).chomp == pointer
      branch = File.read(File.join(entry, "HEAD"), 4096).chomp.delete_prefix("ref: refs/heads/")
      refuse! unless branch.match?(/\A[a-zA-Z0-9][a-zA-Z0-9._\/-]*\z/)
      oid = run("-C", @root, "rev-parse", "--verify", "refs/heads/#{branch}^{commit}")
      refuse! unless oid.match?(/\A[0-9a-f]{40}\z/)
      {"branch" => branch, "start" => oid, "entry" => File.basename(entry)}
    end

    def prepare(directory, binding, origin, account:)
      refuse! unless account.is_a?(String) && account.match?(/\A[a-zA-Z0-9_][a-zA-Z0-9_-]*\z/) && identity == binding
      Dir.mktmpdir(".checkout-", File.dirname(directory)) do |tmp|
        git = File.join(tmp, "git")
        branch = binding.fetch("branch")
        run("init", "--template=", "-q", "--bare", "-b", branch, git)
        args = ["--git-dir", git]
        run(*args, "fetch", "--quiet", "--no-tags", "--no-write-fetch-head", "--update-head-ok",
          File.join(@root, ".git"), "refs/heads/#{branch}:refs/heads/#{branch}")
        refuse! unless run(*args, "rev-parse", "HEAD") == binding.fetch("start")
        run(*args, "config", "core.bare", "false")
        run(*args, "config", "user.name", account)
        run(*args, "config", "user.email", "#{account}@lab.invalid")
        run(*args, "remote", "add", "origin", origin)
        link = File.join(git, "worktrees", binding.fetch("entry"))
        FileUtils.mkdir_p(link)
        File.write(File.join(link, "HEAD"), "ref: refs/heads/#{branch}\n")
        File.write(File.join(link, "commondir"), "../..\n")
        File.write(File.join(link, "gitdir"), File.join(@worktree, ".git") + "\n")
        run("--git-dir", link, "--work-tree", @worktree, "read-tree", "HEAD")
        refuse! if File.exist?(directory) || File.symlink?(directory)
        File.rename(git, directory)
      end
    end

    private

    def run(*args)
      out, _, status = Open3.capture3(ENVIRONMENT, "/usr/bin/git", "-c", "core.hooksPath=/dev/null", *args,
        unsetenv_others: true, chdir: "/")
      refuse! unless status.success?
      out.chomp
    end

    def refuse!
      raise Ace::Overseer::Error, "worker checkout cannot be verified"
    end
  end
end
