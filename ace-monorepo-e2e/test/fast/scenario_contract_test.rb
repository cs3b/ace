# frozen_string_literal: true

require_relative "../test_helper"
require "tmpdir"

class ScenarioContractTest < AceMonorepoE2eTestCase
  SCENARIO_DIR = File.expand_path("../e2e/TS-MONO-001-rubygems-install", __dir__)
  RUNNER_FEATURE = "ace/test/end_to_end_runner"

  # The installed toolchain does not ship ace-test-runner-e2e; the scenario
  # loader contract can only be checked where that gem is available. The
  # file-based contract below still runs everywhere this file loads.
  #
  # "Not available" means exactly one thing: the runner's own entry file is
  # absent. Any other LoadError raised while loading it — a missing dependency
  # of the runner, a file missing from a packaged gem — is a real load failure
  # and is re-raised here, so this file fails to load and the suite aborts
  # loudly instead of verifying through a skip (host gate 8zhtxv on PR #109).
  def self.runner_available?(feature: RUNNER_FEATURE)
    require feature
    true
  rescue LoadError => e
    raise unless e.path == feature

    false
  end

  RUNNER_AVAILABLE = runner_available?

  def test_autonomy_scenarios_load_without_executing_vm_or_model
    skip "ace-test-runner-e2e is not installed" unless RUNNER_AVAILABLE
    loader = Ace::Test::EndToEndRunner::Molecules::ScenarioLoader.new
    {"TS-MONO-003-lab-vm-bootstrap" => %w[TC-001 TC-002 TC-003],
     "TS-MONO-004-lab-vm-recovery" => %w[TC-001 TC-002 TC-003 TC-004]}.each do |name, cases|
      scenario = loader.load(File.expand_path("../e2e/#{name}", __dir__))
      assert_equal cases, scenario.test_cases.map(&:tc_id)
      scenario.test_cases.each { |test_case| refute_empty test_case.declared_artifacts }
    end
  end

  # The artifact-contract validator runs only when the E2E runner loads the
  # scenario, so contract drift (a verify.md path not declared in the runner
  # or scenario.yml) otherwise surfaces only at verification time.
  def test_ts_mono_001_scenario_loads_with_consistent_artifact_contract
    skip "ace-test-runner-e2e is not installed" unless RUNNER_AVAILABLE
    loader = Ace::Test::EndToEndRunner::Molecules::ScenarioLoader.new
    scenario = loader.load(SCENARIO_DIR)

    assert_equal %w[TC-001 TC-002 TC-003 TC-004], scenario.test_cases.map(&:tc_id)
    scenario.test_cases.each do |test_case|
      refute_empty test_case.declared_artifacts,
        "#{test_case.tc_id} must declare its artifact contract"
    end
  end

  # Host gate 8zhtxv: the availability guard may skip only for the runner's
  # own missing entry file. A dependency failure raised while loading an
  # available entry file (partial install, missing gem dependency, file absent
  # from a packaged gem) must surface as a failure, never as a skip.
  def test_availability_guard_raises_for_transitive_load_failures
    Dir.mktmpdir("scenario-contract-guard-") do |dir|
      File.write(File.join(dir, "vcz_broken_runner.rb"),
        'require "vcz_runner_dependency_that_is_missing"')
      $LOAD_PATH.unshift(dir)

      error = assert_raises(LoadError) do
        self.class.runner_available?(feature: "vcz_broken_runner")
      end
      assert_equal "vcz_runner_dependency_that_is_missing", error.path,
        "the transitive failure is re-raised, not reported as not installed"

      refute self.class.runner_available?(feature: "vcz_runner_entry_that_is_missing"),
        "only the entry file's own absence means the runner is not installed"

      File.write(File.join(dir, "vcz_working_runner.rb"), "# loadable entry file\n")
      assert self.class.runner_available?(feature: "vcz_working_runner"),
        "a loadable entry file reports the runner as available"
    ensure
      $LOAD_PATH.delete(dir)
    end
  end

  def test_every_verify_referenced_result_path_is_declared
    # Mirror of the runner's substring contract: each results/tc path in a
    # verify file must appear in the sibling runner file or scenario.yml.
    %w[TC-001-discover-gems TC-002-sandbox-install TC-003-fullindex-fallback
       TC-004-classify-result].each do |base|
      verify = File.read(File.join(SCENARIO_DIR, "#{base}.verify.md"))
      runner = File.read(File.join(SCENARIO_DIR, "#{base}.runner.md"))
      sandbox = File.read(File.join(SCENARIO_DIR, "scenario.yml"))

      verify.scan(%r{results/tc/\d{2}/[^\s`)"',]+}).each do |path|
        declared = runner.include?(path) || sandbox.include?(path)
        assert declared, "#{base}.verify.md references undeclared artifact: #{path}"
      end
    end
  end
end
