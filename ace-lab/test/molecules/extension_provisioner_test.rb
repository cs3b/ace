# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/auto_toolchain"

module Molecules
  # Task 8xs.t.pu0.0: harness extensions project from the installed
  # gem's EXACT declared version into the manifest-declared directory,
  # with a receipt, an actually-loaded version, and a restart signal —
  # never a silent restart. The projection converges the declared
  # account's ownership on the project-bundle (auto) branch; the installed
  # branch (root-owned, root-controlled projections) has its own explicit
  # test below, every other test selects the auto branch.
  class ExtensionProvisionerTest < Minitest::Test
    include AutoToolchain

    RECEIPT = ".ace-lab-extension-projection.json"

    def provisioner(gem_home, dry_run: false)
      Ace::Lab::Molecules::ExtensionProvisioner.new(gem_home: gem_home, dry_run: dry_run)
    end

    # An "installed" gem tree carrying handbook/extensions, the shape
    # RubyGems lays out under GEM_HOME/gems/<name>-<version>.
    def installed_gem(gem_home, name, version, files)
      source = File.join(gem_home, "gems", "#{name}-#{version}", "handbook", "extensions")
      files.each do |relative, content|
        path = File.join(source, relative)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, content)
      end
      source
    end

    def entry(path, gem = "ace-wake")
      {"gem" => gem, "path" => path, "account" => "lab-overseer"}
    end

    def test_installed_projection_refuses_user_controlled_ancestors_before_writing
      previous = ENV["ACE_TOOLCHAIN"]
      ENV["ACE_TOOLCHAIN"] = "installed"
      Dir.mktmpdir do |dir|
        gem_home = File.join(dir, "gems")
        installed_gem(gem_home, "ace-wake", "0.1.0", {"ace-wake/index.js" => "// entry\n"})
        target = File.join(dir, "extensions")
        gems = [{"name" => "ace-wake", "version" => "0.1.0"}]
        [false, true].each do |dry_run|
          report = provisioner(gem_home, dry_run: dry_run).call(extensions: [entry(target)], gems: gems).first
          assert_equal "failed", report.fetch("status")
          assert_match(/not root-controlled/, report.fetch("message"))
          refute File.exist?(target)
        end
      end
    ensure
      previous.nil? ? ENV.delete("ACE_TOOLCHAIN") : ENV["ACE_TOOLCHAIN"] = previous
    end

    def test_projects_from_the_installed_gem_and_records_loaded_version
      Dir.mktmpdir do |dir|
        gem_home = File.join(dir, "gems")
        FileUtils.mkdir_p(gem_home)
        installed_gem(gem_home, "ace-wake", "0.1.0",
          {"ace-wake/index.js" => "// entry\n", "ace-wake/wake/eyes.js" => "// eyes\n"})
        target = File.join(dir, "extensions")

        report = provisioner(gem_home).call(
          extensions: [entry(target)], gems: [{"name" => "ace-wake", "version" => "0.1.0"}]
        ).first

        assert_equal "projected", report["status"]
        assert_equal "0.1.0", report["version"]
        assert_nil report["loaded_version"] # nothing was loaded before
        assert_equal true, report["restart_required"]
        assert_equal "// entry\n", File.read(File.join(target, "ace-wake", "index.js"))

        receipt = JSON.parse(File.read(File.join(target, RECEIPT)))
        assert_equal "ace-wake", receipt["gem"]
        assert_equal "0.1.0", receipt["version"]
        assert_includes receipt["files"], "ace-wake/index.js"
      end
    end

    def test_second_run_is_unchanged_without_restart_need
      Dir.mktmpdir do |dir|
        gem_home = File.join(dir, "gems")
        FileUtils.mkdir_p(gem_home)
        installed_gem(gem_home, "ace-wake", "0.1.0", {"ace-wake/index.js" => "// entry\n"})
        target = File.join(dir, "extensions")
        gems = [{"name" => "ace-wake", "version" => "0.1.0"}]

        provisioner(gem_home).call(extensions: [entry(target)], gems: gems)
        second = provisioner(gem_home).call(extensions: [entry(target)], gems: gems).first

        assert_equal "unchanged", second["status"]
        assert_equal "0.1.0", second["loaded_version"] # the version the harness loaded
        assert_equal false, second["restart_required"]
      end
    end

    def test_version_change_reports_restart_and_updates_loaded_version
      Dir.mktmpdir do |dir|
        gem_home = File.join(dir, "gems")
        FileUtils.mkdir_p(gem_home)
        installed_gem(gem_home, "ace-wake", "0.1.0", {"ace-wake/index.js" => "// v1\n"})
        target = File.join(dir, "extensions")
        gems = [{"name" => "ace-wake", "version" => "0.1.0"}]
        provisioner(gem_home).call(extensions: [entry(target)], gems: gems)

        installed_gem(gem_home, "ace-wake", "0.2.0", {"ace-wake/index.js" => "// v2\n"})
        upgraded = provisioner(gem_home).call(
          extensions: [entry(target)], gems: [{"name" => "ace-wake", "version" => "0.2.0"}]
        ).first

        assert_equal "projected", upgraded["status"]
        assert_equal "0.1.0", upgraded["loaded_version"] # what the running harness still holds
        assert_equal true, upgraded["restart_required"]
        assert_equal "// v2\n", File.read(File.join(target, "ace-wake", "index.js"))
        receipt = JSON.parse(File.read(File.join(target, RECEIPT)))
        assert_equal ["ace-wake/index.js"], receipt.fetch("files")
        repeated = provisioner(gem_home).call(
          extensions: [entry(target)], gems: [{"name" => "ace-wake", "version" => "0.2.0"}]
        ).first
        assert_equal "unchanged", repeated.fetch("status")
        assert_equal false, repeated.fetch("restart_required")
      end
    end

    def test_reprojection_repairs_duplicate_receipt_entries
      Dir.mktmpdir do |dir|
        gem_home = File.join(dir, "gems")
        installed_gem(gem_home, "ace-wake", "0.1.0", {"ace-wake/index.js" => "// entry\n"})
        target = File.join(dir, "extensions")
        gems = [{"name" => "ace-wake", "version" => "0.1.0"}]
        provisioner(gem_home).call(extensions: [entry(target)], gems: gems)
        receipt_path = File.join(target, RECEIPT)
        receipt = JSON.parse(File.read(receipt_path))
        receipt["files"] *= 11
        File.write(receipt_path, JSON.generate(receipt))

        report = provisioner(gem_home).call(extensions: [entry(target)], gems: gems).first
        assert_equal "projected", report.fetch("status")
        assert_equal ["ace-wake/index.js"], JSON.parse(File.read(receipt_path)).fetch("files")
        repeated = provisioner(gem_home).call(extensions: [entry(target)], gems: gems).first
        assert_equal "unchanged", repeated.fetch("status")
      end
    end

    def test_dry_run_predicts_without_writing
      Dir.mktmpdir do |dir|
        gem_home = File.join(dir, "gems")
        FileUtils.mkdir_p(gem_home)
        installed_gem(gem_home, "ace-wake", "0.1.0", {"ace-wake/index.js" => "// entry\n"})
        target = File.join(dir, "extensions")

        report = provisioner(gem_home, dry_run: true).call(
          extensions: [entry(target)], gems: [{"name" => "ace-wake", "version" => "0.1.0"}]
        ).first

        assert_equal "projected", report["status"]
        assert_equal true, report["restart_required"]
        refute File.exist?(target), "dry-run must not create the projection"
      end
    end

    def test_dry_run_does_not_repair_permissions_on_an_unchanged_projection
      Dir.mktmpdir do |dir|
        gem_home = File.join(dir, "gems")
        installed_gem(gem_home, "ace-wake", "0.1.0", {"ace-wake/index.js" => "entry"})
        target = File.join(dir, "extensions")
        gems = [{"name" => "ace-wake", "version" => "0.1.0"}]
        provisioner(gem_home).call(extensions: [entry(target)], gems: gems)
        file = File.join(target, "ace-wake/index.js")
        File.chmod(0o600, file)
        provisioner(gem_home, dry_run: true).call(extensions: [entry(target)], gems: gems)
        assert_equal 0o600, File.stat(file).mode & 0o777
      end
    end

    def test_invalid_receipt_cannot_delete_files_outside_projection
      Dir.mktmpdir do |dir|
        gem_home = File.join(dir, "gems")
        installed_gem(gem_home, "ace-wake", "0.1.0", {"ace-wake/index.js" => "entry"})
        target = File.join(dir, "extensions")
        gems = [{"name" => "ace-wake", "version" => "0.1.0"}]
        provisioner(gem_home).call(extensions: [entry(target)], gems: gems)
        victim = File.join(dir, "victim")
        File.write(victim, "keep")
        File.write(File.join(target, RECEIPT), JSON.generate({"files" => ["../victim"]}))
        report = provisioner(gem_home).call(extensions: [entry(target)], gems: gems).first
        assert_equal "projected", report["status"]
        assert_equal "keep", File.read(victim)
      end
    end

    def test_stale_receipt_files_are_removed_but_user_files_are_kept
      Dir.mktmpdir do |dir|
        gem_home = File.join(dir, "gems")
        FileUtils.mkdir_p(gem_home)
        installed_gem(gem_home, "ace-wake", "0.1.0",
          {"ace-wake/index.js" => "// entry\n", "ace-wake/old.js" => "// old\n"})
        target = File.join(dir, "extensions")
        gems = [{"name" => "ace-wake", "version" => "0.1.0"}]
        provisioner(gem_home).call(extensions: [entry(target)], gems: gems)

        # user-authored extension in the same directory stays untouched
        user_file = File.join(target, "my-own-extension", "index.js")
        FileUtils.mkdir_p(File.dirname(user_file))
        File.write(user_file, "// mine\n")

        # the gem drops old.js in a new version
        installed_gem(gem_home, "ace-wake", "0.2.0", {"ace-wake/index.js" => "// entry2\n"})
        report = provisioner(gem_home).call(
          extensions: [entry(target)], gems: [{"name" => "ace-wake", "version" => "0.2.0"}]
        ).first

        assert_equal "projected", report["status"]
        refute File.exist?(File.join(target, "ace-wake", "old.js"))
        assert_equal "// mine\n", File.read(user_file)
      end
    end

    def test_missing_installed_gem_is_a_classified_failure
      Dir.mktmpdir do |dir|
        gem_home = File.join(dir, "gems")
        FileUtils.mkdir_p(gem_home)
        report = provisioner(gem_home).call(
          extensions: [entry(File.join(dir, "extensions"))],
          gems: [{"name" => "ace-wake", "version" => "0.1.0"}]
        ).first

        assert_equal "failed", report["status"]
        assert_match(/is not installed in runtime/, report["message"])
      end
    end

    # 8xth38bs: a fresh-lab dry run predicts the projection (the gem
    # phase predicts would_install for the same missing gem) instead
    # of reporting a failure the wet run would not produce.
    def test_dry_run_predicts_projection_when_the_source_gem_is_absent
      Dir.mktmpdir do |dir|
        gem_home = File.join(dir, "gems")
        FileUtils.mkdir_p(gem_home)
        target = File.join(dir, "extensions")

        report = provisioner(gem_home, dry_run: true).call(
          extensions: [entry(target)], gems: [{"name" => "ace-wake", "version" => "0.1.0"}]
        ).first

        assert_equal "would_project", report["status"]
        assert_equal "0.1.0", report["version"]
        assert_equal true, report["restart_required"]
        assert_nil report["message"]
        refute File.exist?(target), "dry-run must not create the projection"
      end
    end

    # 8xth38bt: a destination component that is a symlink (and would
    # escape the extensions directory) is refused before any write —
    # in wet AND dry runs (the wet run would refuse the same way).
    def test_symlinked_destination_component_is_refused_before_writes
      Dir.mktmpdir do |dir|
        gem_home = File.join(dir, "gems")
        FileUtils.mkdir_p(gem_home)
        installed_gem(gem_home, "ace-wake", "0.1.0", {"ace-wake/index.js" => "// entry\n"})
        target = File.join(dir, "extensions")
        FileUtils.mkdir_p(target)
        File.symlink(dir, File.join(target, "ace-wake")) # escapes via symlink
        gems = [{"name" => "ace-wake", "version" => "0.1.0"}]

        wet = provisioner(gem_home).call(extensions: [entry(target)], gems: gems).first
        assert_equal "failed", wet["status"]
        assert_match(/symlinked path component would escape the projection directory/, wet["message"])
        refute File.exist?(File.join(dir, "index.js")), "nothing may be written through the symlink"

        dry = provisioner(gem_home, dry_run: true).call(extensions: [entry(target)], gems: gems).first
        assert_equal "failed", dry["status"]
        assert_match(/symlinked path component would escape/, dry["message"])
      end
    end

    # 8xth38bv: projection converges file mode/ownership — a drifted
    # mode is converged back even when the content is unchanged.
    def test_projection_converges_owner_read_write_mode
      Dir.mktmpdir do |dir|
        gem_home = File.join(dir, "gems")
        FileUtils.mkdir_p(gem_home)
        installed_gem(gem_home, "ace-wake", "0.1.0", {"ace-wake/index.js" => "// entry\n"})
        target = File.join(dir, "extensions")
        gems = [{"name" => "ace-wake", "version" => "0.1.0"}]
        lookup = ->(name) { FakeEntry.new(name: name, uid: Process.uid, gid: Process.gid) }
        options = {extensions: [entry(target)], gems: gems}

        Ace::Lab::Molecules::ExtensionProvisioner.new(gem_home: gem_home, account_lookup: lookup)
          .call(**options)
        projected = File.join(target, "ace-wake", "index.js")
        assert_equal 0o644, File.stat(projected).mode & 0o777

        FileUtils.chmod(0o600, projected) # drift: no world read
        report = Ace::Lab::Molecules::ExtensionProvisioner.new(gem_home: gem_home, account_lookup: lookup)
          .call(**options).first

        assert_equal "unchanged", report["status"]
        assert_equal 0o644, File.stat(projected).mode & 0o777
        assert_equal Process.uid, File.stat(projected).uid
      end
    end
  end
end
