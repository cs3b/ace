# frozen_string_literal: true

require_relative "../test_helper"
require "yaml"
require "tmpdir"
require "fileutils"
require "ace/support/config"
require "ace/llm"
require "ace/review"
require "ace/overseer"
require "ace/assign"
require "ace/tmux"

# Project model policy (Captain 8zhsjs, 2026-12-18): every role, every nested
# independent review and every startup selection under .ace/ resolves to Pi
# zai/glm-5.4 with thinking `medium` requested, as a single candidate with no
# fallback to another provider or model.
#
# The selections are exercised through the installed cascade and the same
# resolution code the tools run (RoleResolver/ProviderModelParser, ace-review
# PresetManager, ace-overseer StartContract, ace-assign and ace-tmux
# configuration) against a conflicting user tier that must not win.
class ProjectModelPolicyTest < AceMonorepoE2eTestCase
  REPO_ROOT = File.expand_path("../../..", __dir__)
  POLICY_DIR = File.join(REPO_ROOT, ".ace")

  TARGET = {"provider" => "pi", "model" => "zai/glm-5.4", "thinking_level" => "medium"}.freeze

  # Stale lower-tier configuration that would select other providers or
  # models if the project tier did not replace it.
  CONFLICTING_USER_LLM_CONFIG = <<~YAML
    llm:
      providers:
        active: [codex, pi]
      roles:
        _utility: [claude:haiku]
        review-default: [codex:gpt@ro]
        assign-executor: [pi:zai/glm-5.3-flash:high@yolo]
      fallback:
        enabled: true
        providers: [codex]
  YAML
  CONFLICTING_USER_PI_PROVIDER = <<~YAML
    name: pi
    class: Ace::LLM::Providers::CLI::PiClient
    gem: ace-llm-providers-cli
    models:
      - zai/glm-5.3
    aliases:
      global:
        pi: pi:zai/glm-5.3-flash
      model:
        glm: zai/glm-5.3
  YAML
  # The user tier names another start profile and edits the policy profile:
  # neither may win the startup selection (host 8zhwek).
  CONFLICTING_USER_OVERSEER_CONFIG = <<~YAML
    start:
      scope: project
      profile: user-local
      instructions: wfi://overseer/start
    profiles:
      user-local:
        harness: pi
        model: zai/glm-5.3-flash
        thinking: high
      overseer-default:
        harness: pi
        model: zai/glm-5.3-flash
        thinking: high
  YAML

  def setup
    super
    @original_home = ENV["HOME"]
    @original_cwd = Dir.pwd
    @home = Dir.mktmpdir("ace-model-policy-home-")
    ENV["HOME"] = @home
    write_user_tier("llm/config.yml", CONFLICTING_USER_LLM_CONFIG)
    write_user_tier("llm/providers/pi.yml", CONFLICTING_USER_PI_PROVIDER)
    write_user_tier("overseer/config.yml", CONFLICTING_USER_OVERSEER_CONFIG)
    Dir.chdir(REPO_ROOT)
    reset_memoized_configs
  end

  def teardown
    Dir.chdir(@original_cwd)
    ENV["HOME"] = @original_home
    FileUtils.remove_entry(@home)
    reset_memoized_configs
    super
  end

  # --- Role selection -------------------------------------------------------

  def test_every_shipped_role_name_is_covered_by_the_project_policy
    project_roles = llm_config.get("llm", "roles").keys
    referenced = referenced_role_names
    refute_empty referenced, "role references must be discovered in shipped defaults and project config"
    assert_includes referenced, "review-default"
    assert_includes referenced, "assign-executor"
    missing = (gem_default_llm_roles + referenced) - project_roles
    assert_empty missing, "project .ace/llm/config.yml must define every shipped role: #{missing.join(', ')}"
  end

  def test_every_role_resolves_to_pi_glm54_medium_as_a_single_candidate
    roles = llm_config.get("llm", "roles")
    refute_empty roles
    parser = Ace::LLM::Molecules::ProviderModelParser.new
    roles.each do |name, candidates|
      assert_equal 1, candidates.length, "#{name} must list exactly one candidate"
      parsed = parser.parse("role:#{name}")
      assert_target(parsed, "role:#{name}")
      assert_empty Array(parsed.role_fallbacks), "#{name} must have no fallback candidates"
      assert_equal candidates.first, parsed.to_s, "#{name} round-trips through the parser"
    end
  end

  def test_role_presets_keep_reviews_read_only_and_workers_unrestricted
    roles = llm_config.get("llm", "roles")
    %w[review-default review-synthesizer review-codex review-astra review-claude review-gemini
      planner idea-enhance sim-primary e2e-verifier e2e-reporter].each do |name|
      assert_equal ["pi:zai/glm-5.4:medium@ro"], roles.fetch(name), name
    end
    %w[assign-executor assign-engineer assign-orchestrator e2e-runner e2e-executor doctor].each do |name|
      assert_equal ["pi:zai/glm-5.4:medium@yolo"], roles.fetch(name), name
    end
    %w[_utility _utility-lite commit prompt-enhance docs-analysis compressor sim-synthesis].each do |name|
      assert_equal ["pi:zai/glm-5.4:medium"], roles.fetch(name), "#{name} carries no preset"
    end
  end

  def test_project_tier_overrides_conflicting_user_tier_and_gem_defaults
    config = llm_config
    assert_equal ["pi"], config.get("llm", "providers", "active")
    assert_equal false, config.get("llm", "fallback", "enabled")
    assert_equal [], config.get("llm", "fallback", "providers")
    assert_equal({}, config.get("llm", "fallback", "chains"))
    assert_equal ["pi:zai/glm-5.4:medium@ro"], config.get("llm", "roles", "review-default")
    assert_equal ["pi:zai/glm-5.4:medium"], config.get("llm", "roles", "_utility")
    assert_equal ["pi:zai/glm-5.4:medium@yolo"], config.get("llm", "roles", "assign-executor")

    fallback = Ace::LLM::Models::FallbackConfig.from_hash(config.get("llm", "fallback"))
    assert fallback.disabled?, "no fallback orchestration for project selections"

    configuration = Ace::LLM.configuration
    assert_equal ["pi"], configuration.active_provider_names
    assert configuration.provider_inactive?("codex"), "non-Pi providers are inactive, not fallbacks"
    assert configuration.provider_inactive?("zai"), "the zai API provider is not the Pi provider"

    parser = Ace::LLM::Molecules::ProviderModelParser.new
    assert parser.parse("codex:gpt@ro").invalid?, "explicit non-Pi selectors are refused"
    assert parser.parse("zai:glm-5@ro").invalid?

    # The project provider file replaces the stale user-tier Pi aliases.
    registry = Ace::LLM::Molecules::ClientRegistry.new
    assert_equal "pi:zai/glm-5.4", registry.resolve_alias("pi")
    assert_equal "pi:zai/glm-5.4", registry.resolve_alias("pi:glm")
    assert_equal ["zai/glm-5.4"], registry.models_for_provider("pi")
    assert_equal "pi:zai/glm-5.4", parser.parse("pi:glm").to_s,
      "bare Pi aliases resolve to the mandated model (thinking is the caller's)"
  end

  # --- Nested independent review ------------------------------------------

  def test_review_presets_select_only_role_review_default
    manager = Ace::Review::Molecules::PresetManager.new(project_root: REPO_ROOT)
    project_presets = Dir.glob(File.join(POLICY_DIR, "review/presets/*.yml")).sort
    refute_empty project_presets
    project_presets.each do |path|
      name = File.basename(path, ".yml")
      resolved = manager.resolve_preset(name)
      refute_nil resolved, "#{name} preset must resolve"
      assert_equal ["role:review-default"], resolved[:models], "#{name} must select role:review-default only"
      parsed = Ace::LLM::Molecules::ProviderModelParser.new.parse(resolved[:models].first)
      assert_target(parsed, "#{name} models")
      assert_equal "ro", parsed.preset, "#{name} reviews read-only"
    end
  end

  def test_nested_review_synthesis_and_candidate_paths_resolve_through_project_roles
    parser = Ace::LLM::Molecules::ProviderModelParser.new
    assert_equal "role:review-default", Ace::Review.get("defaults", "model")
    assert_equal "role:review-synthesizer", Ace::Review.get("feedback", "synthesis_model")
    [
      Ace::Review.get("defaults", "model"),
      Ace::Review.get("feedback", "synthesis_model"),
      Ace::Review::Organisms::PreparedCandidateReview::CANDIDATE_MODEL,
      Ace::Review::Organisms::PreparedCandidateReview::CANDIDATE_SYNTHESIS_MODEL
    ].each do |selector|
      parsed = parser.parse(selector)
      assert_target(parsed, selector)
      assert_equal "ro", parsed.preset, selector
    end
  end

  # --- Startup selection ----------------------------------------------------

  def test_overseer_start_profile_is_pi_glm54_medium
    plan = Ace::Overseer::Atoms::StartContract.normalize(Ace::Overseer.config_at(REPO_ROOT))
    assert_equal "overseer-default", plan["profile_name"], "the user tier's start.profile must not win"
    assert_equal({"harness" => "pi", "model" => "zai/glm-5.4", "thinking" => "medium"}, plan["profile"],
      "the user tier's edit of the policy profile must not win")
  end

  def test_assign_fork_execution_selects_role_assign_executor
    selector = Ace::Assign.config.fetch("execution").fetch("provider")
    assert_equal "role:assign-executor", selector
    parsed = Ace::LLM::Molecules::ProviderModelParser.new.parse(selector)
    assert_target(parsed, selector)
    assert_equal "yolo", parsed.preset, "assignment drivers execute unrestricted"
  end

  def test_tmux_work_on_task_panes_start_through_roles
    loader = Ace::Tmux::Molecules::PresetLoader.new(gem_root: gem_root("ace-tmux"), start_path: REPO_ROOT)
    window = loader.load("windows", "work-on-task")
    refute_nil window, "project work-on-task window must exist"
    pane_names = window.fetch("panes").filter_map { |pane| pane["preset"] if pane.is_a?(Hash) }
    assert_includes pane_names, "work-on-task-driver"
    refute_includes pane_names, "work-on-task-codex", "no provider-named driver pane"

    project_panes = Dir.glob(File.join(POLICY_DIR, "tmux/panes/*.yml")).sort
    refute_empty project_panes
    project_panes.each do |path|
      name = File.basename(path, ".yml")
      preset = loader.load("panes", name)
      refute_nil preset, "#{name} pane preset must load"
      Array(preset["commands"]).each do |command|
        next unless command.start_with?("ace-llm ")

        # The first selector-shaped token (role:… or provider:…) is the model
        # argument wherever it sits in the command.
        selector = command.split(" ").find { |token| token.match?(/\A[a-z][a-z0-9_-]*:/) }
        refute_nil selector, "#{name}: ace-llm command has no model selector: #{command}"
        assert_match(/\Arole:/, selector, "#{name} must select through a role, not a provider: #{command}")
        assert_target(Ace::LLM::Molecules::ProviderModelParser.new.parse(selector), "#{name}: #{command}")
      end
    end
    driver = loader.load("panes", "work-on-task-driver")
    assert_equal ['ace-llm role:assign-executor "/as-assign-drive" --interactive'], driver["commands"]
  end

  def test_every_other_project_selector_is_role_based_and_resolves_to_the_target
    e2e = project_yaml("e2e-runner/config.yml")
    assert_equal ["pi"], e2e.fetch("providers").fetch("cli")
    selectors = [
      e2e.dig("execution", "provider"),
      e2e.dig("execution", "runner_provider"),
      e2e.dig("execution", "verifier_provider"),
      e2e.dig("reporting", "model"),
      project_yaml("git/commit.yml").dig("git", "model"),
      project_yaml("prompt-prep/config.yml").dig("enhance", "model"),
      project_yaml("docs/config.yml").dig("llm", "model"),
      project_yaml("task/config.yml").dig("task", "doctor_agent_model"),
      project_yaml("task/config.yml").dig("task", "plan", "model"),
      project_yaml("review/config.yml").dig("defaults", "model"),
      project_yaml("review/config.yml").dig("feedback", "synthesis_model"),
      project_yaml("assign/config.yml").dig("execution", "provider")
    ]
    parser = Ace::LLM::Molecules::ProviderModelParser.new
    selectors.each do |selector|
      assert_kind_of String, selector, "expected a role selector string"
      assert_match(/\Arole:[a-z0-9_-]+\z/, selector, "project selectors are role references")
      assert_target(parser.parse(selector), selector)
    end
  end

  # Scan every parsed project YAML value for a hard-coded provider:model pin
  # that would bypass the role policy. Only .ace/llm/ names concrete models;
  # everything else selects through a role (bare provider names such as the
  # Pi harness or the e2e CLI provider list are not model pins). The provider
  # set is the one the installed cascade knows (gem defaults, project and
  # user tiers), so a new provider cannot slip past a stale hand-written list.
  def test_no_project_config_pins_a_model_outside_the_role_policy
    providers = Ace::LLM.configuration.configured_provider_names
    refute_empty providers, "the installed cascade must know at least one provider"
    pin = /\A(?:#{providers.map { |name| Regexp.escape(name) }.join("|")}):/
    pins = Dir.glob(File.join(POLICY_DIR, "**/*.yml")).sort.flat_map do |path|
      next [] if path.include?("/nav/") || path.start_with?(File.join(POLICY_DIR, "llm/"))

      relative = path.sub("#{REPO_ROOT}/", "")
      string_values(load_yaml(path)).map do |value|
        [relative, value] if value.match?(pin)
      end.compact
    end
    assert_empty pins, "model pins outside .ace/llm/: #{pins.inspect}"
  end

  private

  def string_values(value)
    case value
    when String then [value]
    when Array then value.flat_map { |item| string_values(item) }
    when Hash then value.values.flat_map { |item| string_values(item) }
    else []
    end
  end

  def assert_target(parsed, label)
    assert parsed.valid?, "#{label}: #{parsed.error}"
    TARGET.each do |key, value|
      assert_equal value, parsed.public_send(key), "#{label} #{key}"
    end
  end

  def write_user_tier(relative, content)
    path = File.join(@home, ".ace", relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end

  def reset_memoized_configs
    Ace::LLM.reset_configuration!
    Ace::Overseer.reset_config!
    Ace::Assign.reset_config!
    Ace::Review.reset_config!
    Ace::Support::Config.reset_config!
  end

  def project_yaml(relative)
    load_yaml(File.join(POLICY_DIR, relative)) || {}
  end

  def gem_root(name)
    Gem.loaded_specs[name]&.full_gem_path || Gem::Specification.find_by_name(name).full_gem_path
  end

  def llm_config
    @llm_config ||= Ace::Support::Config.create(
      test_mode: false,
      start_path: REPO_ROOT,
      gem_path: gem_root("ace-llm")
    ).resolve_namespace("llm")
  end

  def gem_default_llm_roles
    load_yaml(File.join(gem_root("ace-llm"), ".ace-defaults", "llm", "config.yml"))
          .fetch("llm").fetch("roles").keys
  end

  # Role names referenced by shipped defaults (this checkout's ace-* packages
  # and the installed ace-* gems), by role string literals in their Ruby
  # code, and by project configuration outside the role policy itself.
  # Derived from the files so the coverage assertion cannot drift from what
  # consumers actually select.
  def referenced_role_names
    yaml_files = Dir.glob(File.join(REPO_ROOT, "ace-*", ".ace-defaults", "**", "*.yml")) +
                 installed_ace_gems.flat_map { |gem| Dir.glob(File.join(gem.full_gem_path, ".ace-defaults", "**", "*.yml")) } +
                 Dir.glob(File.join(POLICY_DIR, "**", "*.yml")).reject { |path| path.start_with?(File.join(POLICY_DIR, "llm/")) }
    ruby_files = Dir.glob(File.join(REPO_ROOT, "ace-*", "lib", "**", "*.rb"))
    from_yaml = yaml_files.flat_map do |path|
      string_values(load_yaml(path)).flat_map { |value| value.scan(/\brole:([a-z0-9_-]+)/).flatten }
    end
    from_ruby = ruby_files.flat_map { |path| File.read(path).scan(/"role:([a-z0-9_-]+)/).flatten }
    (from_yaml + from_ruby).uniq
  end

  def installed_ace_gems
    Gem::Specification.select { |spec| spec.name.start_with?("ace-") }
  end

  # A parse problem in a shipped or project default must name the file.
  def load_yaml(path)
    YAML.safe_load_file(path, aliases: true, permitted_classes: [Date])
  rescue Psych::Exception => e
    raise Psych::Exception, "#{path}: #{e.message}"
  end
end
