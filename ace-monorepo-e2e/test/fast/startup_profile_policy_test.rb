# frozen_string_literal: true

require_relative "../test_helper"
require "fileutils"
require "json"
require "open3"
require "tmpdir"
require "ace/overseer"

# Portable startup model policy (host 8zhwek; decision 8zhvql32).
#
# The project tier names the start profile — `start.profile:
# overseer-default`, Pi zai/glm-5.4 with thinking `medium` — and sets
# nothing else: the start scope, the start instructions, the runtime and the
# toolchain belong to the host tier. This file proves the EFFECTIVE selection
# with the installed `ace-overseer start --dry-run` in an isolated checkout
# whose only project-tier file is this repository's `.ace/overseer/config.yml`
# and whose synthetic HOME carries a user tier that conflicts with the policy
# in every way a user tier can:
#
# - the user tier names its own start profile (`user-local`, another model):
#   the project tier wins, the selected profile is `overseer-default`;
# - the user tier edits the policy profile's content: the project tier wins;
# - the user tier chooses its own runtime and toolchain: they pass through
#   untouched (the project pins neither);
# - the foreground plan's Pi argv carries `--model zai/glm-5.4 --thinking
#   medium`;
# - a start whose tiers declare no scope refuses explicitly instead of
#   selecting a model, and a `--scope` that disagrees with the host-declared
#   scope is refused by name. Installed ace-overseer 0.31.6 treats any
#   `start` key as an explicit start configuration, so a project tier that
#   names its profile cannot also rely on the first-run bootstrap for the
#   host-owned keys; the refusal is the intended safe outcome (nothing starts
#   on a non-policy model). When a later ace-overseer fills the host-owned
#   keys per key, update the refusal expectations — never the policy ones.
#
# Every check executes: the installed binary is required, never skipped for.
class StartupProfilePolicyTest < AceMonorepoE2eTestCase
  REPO_ROOT = File.expand_path("../../..", __dir__)
  PROJECT_CONFIG = File.join(REPO_ROOT, ".ace", "overseer", "config.yml")
  POLICY_PROFILE_NAME = "overseer-default"
  POLICY_PROFILE = {"harness" => "pi", "model" => "zai/glm-5.4", "thinking" => "medium"}.freeze
  # Keys the project tier must leave to the host (decision 8zhvql32).
  HOST_OWNED_START_KEYS = %w[scope instructions].freeze
  HOST_OWNED_KEYS = %w[runtime toolchain].freeze

  # A user tier that conflicts with the policy in every way a user tier can.
  CONFLICTING_USER_CONFIG = <<~YAML
    runtime: tmux
    toolchain: auto
    start:
      scope: project
      profile: user-local
      instructions: wfi://overseer/start
    profiles:
      user-local:
        harness: pi
        model: test/other
        thinking: low
      overseer-default:
        harness: pi
        model: test/other
        thinking: low
  YAML
  # A host tier declaring lab scope while still naming another profile.
  LAB_SCOPE_USER_CONFIG = <<~YAML
    start:
      scope: lab
      profile: user-local
      instructions: wfi://overseer/lab-start
    profiles:
      user-local:
        harness: pi
        model: test/other
        thinking: low
  YAML

  def test_project_tier_names_the_policy_profile_and_nothing_else
    config = YAML.safe_load_file(PROJECT_CONFIG)
    assert_equal POLICY_PROFILE_NAME, config.dig("start", "profile"),
      "the project tier must name the policy profile so a user tier cannot redirect the startup selection"
    assert_empty(config.fetch("start").keys - %w[profile],
      "the project tier must not pin host-owned start keys: #{HOST_OWNED_START_KEYS.join(', ')}")
    HOST_OWNED_KEYS.each do |key|
      refute config.key?(key), "the project tier must not pin the host-owned '#{key}'"
    end
    assert_equal POLICY_PROFILE, config.fetch("profiles").fetch(POLICY_PROFILE_NAME)
    assert_equal [POLICY_PROFILE_NAME], config.fetch("profiles").keys, "only the policy profile is declared"
  end

  def test_conflicting_named_user_profile_does_not_win_the_project_scope_selection
    with_isolated_checkout(CONFLICTING_USER_CONFIG) do |repo, home|
      report = start_dry_run(repo, home, "--scope", "project")
      assert_equal "project", report["scope"], "the host tier's scope applies"
      assert_equal POLICY_PROFILE_NAME, report["profile"],
        "the user tier's start.profile must not win the startup selection"
      assert_equal "wfi://overseer/start", report.dig("instructions", "source"), "the host tier's instructions apply"

      effective = config_at(repo, home).fetch("profiles").fetch(report["profile"])
      assert_equal POLICY_PROFILE, effective, "the user tier's edit of the policy profile content must not win"
    end
  end

  def test_foreground_plan_builds_the_policy_argv_under_a_conflicting_user_tier
    with_isolated_checkout(LAB_SCOPE_USER_CONFIG) do |repo, home|
      report = start_dry_run(repo, home) # bare start: the foreground lab plan
      assert_equal "lab", report["scope"], "the host tier's scope applies"
      assert_equal POLICY_PROFILE_NAME, report["profile"], "the user tier's start.profile must not win"

      command = report.fetch("command")
      assert_equal "pi", command.first, "the policy harness"
      assert_argument command, "--model", "zai/glm-5.4"
      assert_argument command, "--thinking", "medium"
    end
  end

  def test_start_without_a_host_declared_scope_refuses_explicitly_and_selects_nothing
    with_isolated_checkout(nil) do |repo, home|
      stdout, stderr, status = start_raw(repo, home, "--scope", "project", "--dry-run", "--format", "json")
      refute status.success?, "a start that cannot apply the host-owned scope must not succeed"
      assert_match(/start section key 'scope' is required/, stdout + stderr,
        "the refusal names the missing host-owned key")
      report = parse_report(stdout)
      assert_equal "blocked", report["status"]
      assert_nil report["profile"], "no profile is selected on refusal"
    end
  end

  def test_scope_disagreement_with_the_host_tier_is_refused_by_name
    with_isolated_checkout(CONFLICTING_USER_CONFIG) do |repo, home|
      stdout, _stderr, status = start_raw(repo, home, "--scope", "lab", "--dry-run", "--format", "json")
      refute status.success?, "a scope that disagrees with the host-declared scope must not start"
      assert_match(/configured start scope 'project' conflicts with requested 'lab'/, stdout)
      assert_nil parse_report(stdout)["profile"], "no profile is selected on refusal"
    end
  end

  def test_host_transport_and_toolchain_choices_pass_through_untouched
    with_isolated_checkout(CONFLICTING_USER_CONFIG) do |repo, home|
      config = config_at(repo, home)
      assert_equal "tmux", config["runtime"], "the host tier's runtime passes through"
      assert_equal "auto", config["toolchain"], "the host tier's toolchain passes through"
    end

    with_isolated_checkout(nil) do |repo, home|
      config = config_at(repo, home)
      assert_equal "auto", config["runtime"], "without a host tier the shipped default applies"
      assert_nil config["toolchain"], "without a host tier nothing is pinned"
    end
  end

  private

  # An isolated git checkout whose only project-tier file is this
  # repository's .ace/overseer/config.yml (the candidate under test), plus a
  # synthetic HOME whose ~/.ace/overseer/config.yml is the given user tier.
  def with_isolated_checkout(user_config)
    Dir.mktmpdir("startup-profile-policy-") do |dir|
      repo = File.join(dir, "repo")
      home = File.join(dir, "home")
      FileUtils.mkdir_p([File.join(repo, ".ace", "overseer"), File.join(home, ".ace", "overseer")])
      FileUtils.cp(PROJECT_CONFIG, File.join(repo, ".ace", "overseer", "config.yml"))
      File.write(File.join(home, ".ace", "overseer", "config.yml"), user_config) if user_config
      git = ->(args) { Open3.capture3("git", "-C", repo, *args) }
      _out, err, status = git.call(["init", "-q"])
      raise "git init failed in the isolated checkout: #{err}" unless status.success?

      yield File.realpath(repo), home
    end
  end

  def start_raw(repo, home, *args)
    Open3.capture3(start_env(home), overseer_bin, "start", *args, chdir: repo)
  end

  def start_dry_run(repo, home, *args)
    stdout, stderr, status = start_raw(repo, home, *args, "--dry-run", "--format", "json")
    assert status.success?, "ace-overseer start #{args.join(' ')} --dry-run failed: #{stdout}#{stderr}"
    report = parse_report(stdout)
    assert_equal "dry_run", report["status"], report["message"]
    report
  end

  # The installed launcher the lab runs (never a checkout binstub). The
  # hermetic test environment carries GEM_HOME/GEM_PATH for it.
  def overseer_bin
    path = File.join(Gem.bindir, "ace-overseer")
    raise "installed ace-overseer launcher not found at #{path}" unless File.executable?(path)

    path
  end

  def start_env(home)
    ENV.to_h.merge("HOME" => home, "ACE_TOOLCHAIN" => "installed")
  end

  # The resolved overseer cascade for the isolated checkout (defaults, the
  # synthetic user tier and its project tier) read the way the lab reads a
  # foreign project: location-scoped, memoized config untouched.
  def config_at(repo, home)
    original_home = ENV["HOME"]
    ENV["HOME"] = home
    Ace::Overseer.config_at(repo)
  ensure
    ENV["HOME"] = original_home
  end

  # A refused start prints the message before the blocked report.
  def parse_report(stdout)
    json = stdout[stdout.index("{")..] || stdout
    JSON.parse(json)
  rescue JSON::ParserError => e
    raise "no ace-overseer report in output: #{stdout.inspect} (#{e.message})"
  end

  def assert_argument(argv, flag, value)
    index = argv.index(flag)
    refute_nil index, "#{flag.inspect} missing from #{argv.inspect}"
    assert_equal value, argv[index + 1], flag
  end
end
