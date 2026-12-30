# frozen_string_literal: true

require_relative "../../test_helper"
require "tmpdir"
require "ace/test_runner/molecules/report_storage"
require "ace/test_runner/molecules/affected_diagnostics"
require "ace/test_runner/molecules/package_inputs"

class ReportIdentityTest < Minitest::Test
  def test_symlinked_root_has_the_same_saved_and_resolved_identity
    Dir.mktmpdir do |dir|
      root = File.join(dir, "root")
      FileUtils.mkdir_p(root)
      link = File.join(dir, "link")
      File.symlink(root, link)
      store = Ace::TestRunner::Molecules::ReportStorage.new(base_dir: link)
      run = store.reserve
      id = File.basename(run)
      File.write(File.join(run, "summary.json"), JSON.generate(execution_id: id))
      assert_equal run, store.resolve_run(id)
      assert_equal File.realpath(run), run
      nested = File.join(run, SecureRandom.uuid)
      FileUtils.mkdir_p(nested)
      File.write(File.join(nested, "summary.json"), JSON.generate(execution_id: File.basename(nested)))
      assert_raises(Ace::TestRunner::Error) { store.resolve_run(File.basename(nested)) }
      foreign = File.join(root, "unrelated")
      FileUtils.mkdir_p(foreign)
      old = {timestamp: "2020-01-01T00:00:00Z", success: true, total: 1, passed: 1, failed: 0}
      File.write(File.join(foreign, "summary.json"), JSON.generate(old.merge(execution_id: "unrelated")))
      unidentified = store.reserve
      File.write(File.join(unidentified, "summary.json"), JSON.generate(old))
      mismatch = store.reserve
      File.write(File.join(mismatch, "summary.json"), JSON.generate(old.merge(execution_id: id)))
      assert_empty store.cleanup_old_reports(keep: 0, max_age_days: 1)
      assert File.exist?(foreign)
      assert File.exist?(unidentified)
      assert File.exist?(mismatch)
      assert File.exist?(nested)
    end
  end

  def test_invalid_planner_cannot_run_or_claim_success
    Dir.mktmpdir do |dir|
      ["/denied.mjs", "../denied.mjs", "missing.mjs"].each do |script|
        result = Ace::TestRunner::Molecules::AffectedDiagnostics.new(dir, script).call("fixed")
        assert_equal false, result["available"]
        assert_equal false, result["executed"]
        assert_equal "fixed", result["ace_base"]
      end
    end
  end

  def test_malformed_dependency_data_does_not_escape_as_an_unexpected_error
    inputs = Ace::TestRunner::Molecules::PackageInputs
    assert_empty inputs.npm_dependencies('{"dependencies":null}')
    assert_raises(Ace::TestRunner::Error) { inputs.npm_dependencies("[]") }
    assert_raises(Ace::TestRunner::Error) { inputs.npm_dependencies('{"dependencies":false}') }
  end
end
