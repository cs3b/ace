# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/auto_toolchain"

module Organisms
  # Prepare composes the gemset and extension provisioners, whose
  # installed-mode posture (root-controlled runtimes and projections) the
  # lab installer exercises under its own account; these tests converge a
  # fixture account's directories on the project-bundle (auto) branch.
  class PrepareTest < Minitest::Test
    include AutoToolchain

    def self_entry(username, dir = "/home/#{username}")
      FakeEntry.new(name: username, uid: Process.uid, gid: Process.gid, dir: dir)
    end

    MANIFEST = <<~YAML
      ---
      schema_version: 1
      machine: lab01
      accounts:
        - username: ace-worker
          role: worker
          create: false
          home: /srv/nonexistent-labs-root/home/ace-worker
      directories:
        - path: /srv/nonexistent-labs-root/labs
          owner: ace-worker
          mode: "0750"
      keys:
        - account: ace-worker
      roles:
        - id: worker
          account: ace-worker
          instructions: wfi://assign/work
    YAML

    # The trusted-read seam is stubbed at the GrantResolver boundary: the
    # loader's fail-closed behavior has its own tests. Directories point
    # under a nonexistent root so the real filesystem tests exercise the
    # tmpdir paths created per test below. The passwd entry matches the
    # gsub'd manifest home so existing accounts report no home drift.
    def with_manifest(yaml = MANIFEST, lookup: nil, **options, &block)
      Dir.mktmpdir do |dir|
        manifest = yaml.gsub("/srv/nonexistent-labs-root", dir)
        lookup ||= ->(name) { self_entry(name, File.join(dir, "home", name)) }
        Ace::Lab::Molecules::GrantResolver.stub :read_verified, manifest do
          organism = Ace::Lab::Organisms::Prepare.new(
            manifest_path: "/etc/lab/ace-lab/install.yml",
            account_lookup: lookup,
            platform: "linux",
            **options
          )
          block.call(organism, dir)
        end
      end
    end

    def test_full_manifest_aggregates_ok_in_fixed_section_order
      with_manifest do |organism, dir|
        report = organism.call

        assert_equal true, report["ok"]
        assert_equal false, report["dry_run"]
        assert_equal "lab01", report["machine"]
        assert_equal "/etc/lab/ace-lab/install.yml", report["manifest"]
        assert_equal ["ok", "dry_run", "machine", "manifest", "accounts", "directories", "keys", "roles", "gems",
          "extensions"], report.keys
        assert_equal [{"username" => "ace-worker", "status" => "exists",
                       "uid" => Process.uid, "message" => nil}], report["accounts"]
        assert_equal "created", report["directories"].first["status"]
        assert_equal "created", report["keys"].first["status"]
        assert_match(/\ASHA256:/, report["keys"].first["fingerprint"])
        assert_equal "verified", report["roles"].first["status"]
        assert_empty report["gems"]
        assert File.directory?(File.join(dir, "labs"))
      end
    end

    # --- gem set convergence (gad.2 gap #1, owner spec 8xg.t.sbz.7) ----

    def test_declared_gem_set_converges_into_the_runtime_after_roles
      Dir.mktmpdir do |gemdir|
        gem_home = build_and_install_gem(gemdir, "ace-lab-probe", "0.13.0")
        manifest = MANIFEST + <<~YAML
          gemset:
            gem_home: #{gem_home}
            gems:
              - name: ace-lab-probe
                version: 0.13.0
        YAML
        with_manifest(manifest) do |organism, _dir|
          report = with_local_gem_source(gem_home) { organism.call }

          assert_equal true, report["ok"], report.inspect
          assert_equal "installed", report["gems"].first["status"]
          assert_equal "ace-lab-probe", report["gems"].first["name"]
          assert_equal gem_home, report["gems"].first["gem_home"]
        end
      end
    end

    def test_dry_run_predicts_gem_installation_without_touching_the_runtime
      Dir.mktmpdir do |gemdir|
        gem_home = File.join(gemdir, "runtime", RUBY_ENGINE, RbConfig::CONFIG.fetch("ruby_version"))
        FileUtils.mkdir_p(gem_home)
        manifest = MANIFEST + <<~YAML
          gemset:
            gem_home: #{gem_home}
            gems:
              - name: ace-lab-probe
                version: 0.13.0
        YAML
        with_manifest(manifest, dry_run: true) do |organism, _dir|
          report = organism.call

          assert_equal true, report["ok"]
          assert_equal "would_install", report["gems"].first["status"]
          # prediction with zero mutations: the runtime stays empty
          assert_equal [], Dir.children(gem_home)
        end
      end
    end

    # 8xs.t.pu0.0: prepare converges declared extension projections
    # from the installed gem's exact declared version and reports the
    # loaded version plus the restart need.
    def test_gemset_extensions_project_from_the_installed_exact_version
      Dir.mktmpdir do |gemdir|
        gem_home = File.join(gemdir, "runtime", RUBY_ENGINE, RbConfig::CONFIG.fetch("ruby_version"))
        FileUtils.mkdir_p(gem_home)
        source = File.join(gem_home, "gems", "ace-wake-probe-0.1.0", "handbook", "extensions")
        FileUtils.mkdir_p(File.join(source, "ace-wake-probe"))
        File.write(File.join(source, "ace-wake-probe", "index.js"), "// entry\n")
        target = File.join(gemdir, "pi-extensions")

        manifest = MANIFEST + <<~YAML
          gemset:
            gem_home: #{gem_home}
            gems:
              - name: ace-wake-probe
                version: 0.1.0
            extensions:
              - gem: ace-wake-probe
                path: #{target}
                account: ace-worker
        YAML
        runner = lambda do |argv|
          if argv.include?("list")
            {"status" => "ok", "out" => "ace-wake-probe (0.1.0)\n", "err" => ""}
          elsif argv.include?("dependency")
            {"status" => "ok", "out" => "ace-wake-probe (0.1.0)\n", "err" => ""}
          else
            {"status" => "ok", "out" => "", "err" => ""}
          end
        end

        with_manifest(manifest, runner: runner) do |organism, _dir|
          report = organism.call

          assert_equal "installed", report["gems"].first["status"]
          extension = report["extensions"].first
          assert_equal "projected", extension["status"]
          assert_equal "0.1.0", extension["version"]
          assert_nil extension["loaded_version"]
          assert_equal true, extension["restart_required"]
          assert_equal "// entry\n", File.read(File.join(target, "ace-wake-probe", "index.js"))

          second = organism.call
          assert_equal "unchanged", second["extensions"].first["status"]
          assert_equal "0.1.0", second["extensions"].first["loaded_version"]
          assert_equal false, second["extensions"].first["restart_required"]
        end
      end
    end

    def test_missing_gem_runtime_requires_privileges_and_fails_the_aggregate
      Dir.mktmpdir do |gemdir|
        manifest = MANIFEST + <<~YAML
          gemset:
            gem_home: #{gemdir}/runtime
            gems:
              - name: ace-lab-probe
                version: 0.13.0
        YAML
        with_manifest(manifest) do |organism, _dir|
          report = organism.call

          assert_equal false, report["ok"]
          gem = report["gems"].first
          assert_equal "failed", gem["status"]
          assert_match(/requires administrator privileges/, gem["message"])
        end
      end
    end

    def test_dry_run_predicts_the_wet_runtime_privilege_failure
      Dir.mktmpdir do |gemdir|
        manifest = MANIFEST + <<~YAML
          gemset:
            gem_home: #{gemdir}/runtime
            gems:
              - name: ace-lab-probe
                version: 0.13.0
        YAML
        with_manifest(manifest, dry_run: true) do |organism, _dir|
          report = organism.call

          assert_equal false, report["ok"]
          assert_equal "failed", report["gems"].first["status"]
          assert_match(/requires administrator privileges/, report["gems"].first["message"])
        end
      end
    end

    def test_account_failure_fails_dependent_keys_and_roles_not_ok
      with_manifest(lookup: ->(_name) { nil }) do |organism, dir|
        report = organism.call

        assert_equal false, report["ok"]
        assert_equal "failed", report["accounts"].first["status"]
        assert_match(/does not exist/, report["accounts"].first["message"])
        key = report["keys"].first
        assert_equal "failed", key["status"]
        assert_match(/account 'ace-worker' is not available; fix the account phase first/, key["message"])
        role = report["roles"].first
        assert_equal "failed", role["status"]
        assert_match(/fix the account phase first/, role["message"])
        # no key material was created for a failed account
        refute File.exist?(File.join(dir, "home", "ace-worker", ".ssh"))
      end
    end

    # PR #392 F4: a broken pre-existing key pair must fail the key item
    # and with it the whole aggregate (`ok` false) — readiness can never
    # be announced over useless key files.
    def test_broken_key_pair_fails_key_item_and_aggregate_report
      with_manifest do |organism, dir|
        ssh = File.join(dir, "home", "ace-worker", ".ssh")
        FileUtils.mkdir_p(ssh)
        private_path = File.join(ssh, "id_ed25519")
        File.write(private_path, "not a private key")
        File.chmod(0o600, private_path)
        File.write("#{private_path}.pub", "not a public key")
        File.chmod(0o644, "#{private_path}.pub")

        report = organism.call

        assert_equal false, report["ok"]
        key = report["keys"].first
        assert_equal "failed", key["status"]
        assert_nil key["fingerprint"]
        assert_match(/not usable/, key["message"])
        # the unknown pair is left untouched for manual resolution
        assert_equal "not a private key", File.read(private_path)
      end
    end

    def test_dry_run_predicts_all_sections_without_filesystem_mutation
      with_manifest(dry_run: true) do |organism, dir|
        report = organism.call

        assert_equal "would_create", report["directories"].first["status"]
        assert_equal "would_create", report["keys"].first["status"]
        assert_equal true, report["dry_run"]
        # dry run reports protocol roles as verified (read-only check)
        assert_equal "verified", report["roles"].first["status"]
        refute File.exist?(File.join(dir, "labs"))
        refute File.exist?(File.join(dir, "home"))
      end
    end

    # Round-3 MEDIUM: a permanently-failed owner account must turn the
    # missing-directory prediction into the wet run's owner_unavailable
    # failure — dry-run stays a faithful prediction (QA 4).
    def test_dry_run_failed_owner_account_predicts_directory_failure_not_would_create
      with_manifest(lookup: ->(_name) { nil }, dry_run: true) do |organism, dir|
        report = organism.call

        assert_equal "failed", report["accounts"].first["status"]
        directory = report["directories"].first
        assert_equal "failed", directory["status"]
        assert_match(/owner account 'ace-worker' is not available/, directory["message"])
        assert_match(/fix the account phase first/, directory["message"])
        refute File.exist?(File.join(dir, "labs"))
      end
    end

    # Round-3 LOW: linux uid-lag edge — an account created whose uid is
    # not yet resolvable did NOT fail the account phase, so its keys
    # must not claim "fix the account phase first" (QA wording).
    def test_created_but_unresolved_account_fails_keys_with_rerun_message
      with_manifest(
        MANIFEST.gsub("create: false", "create: true"),
        lookup: ->(_name) { nil },
        privileged: -> { true },
        runner: ->(_argv) { {"status" => "ok", "out" => "", "err" => ""} }
      ) do |organism, _dir|
        report = organism.call

        account = report["accounts"].first
        assert_equal "created", account["status"]
        assert_nil account["uid"]
        key = report["keys"].first
        assert_equal "failed", key["status"]
        assert_match(/was created but its uid is not yet resolvable; rerun ace-lab prepare/,
          key["message"])
        refute_match(/fix the account phase first/, key["message"])
      end
    end

    # Round-5: the unresolved-uid remedy is threaded into directories
    # and roles too (mirroring keys) — the account phase succeeded, so
    # the remedy is a convergence rerun, never "fix the account phase".
    def test_created_but_unresolved_account_fails_directories_and_roles_with_rerun_message
      with_manifest(
        MANIFEST.gsub("create: false", "create: true"),
        lookup: ->(_name) { nil },
        privileged: -> { true },
        runner: ->(_argv) { {"status" => "ok", "out" => "", "err" => ""} }
      ) do |organism, dir|
        report = organism.call

        assert_equal "created", report["accounts"].first["status"]
        assert_nil report["accounts"].first["uid"]
        directory = report["directories"].first
        assert_equal "failed", directory["status"]
        assert_match(/owner account 'ace-worker' was created but its uid is not yet resolvable; rerun ace-lab prepare/,
          directory["message"])
        refute_match(/fix the account phase first/, directory["message"])
        role = report["roles"].first
        assert_equal "failed", role["status"]
        assert_match(/account 'ace-worker' was created but its uid is not yet resolvable; rerun ace-lab prepare/,
          role["message"])
        refute_match(/fix the account phase first/, role["message"])
        # nothing was created for an unresolved owner
        refute File.exist?(File.join(dir, "labs"))
      end
    end

    # The fresh-machine flow dry-run exists to predict: the account does
    # not exist in passwd yet (lookup nil, exactly what production's
    # Etc.getpwnam returns), the account phase would create it, and the
    # downstream sections must predict would_* instead of failing their
    # dependencies.
    def test_dry_run_on_fresh_machine_predicts_would_create_keys_and_verified_roles
      with_manifest(
        MANIFEST.gsub("create: false", "create: true"),
        lookup: ->(_name) { nil }, privileged: -> { true }, dry_run: true
      ) do |organism, dir|
        report = organism.call

        assert_equal true, report["ok"]
        assert_equal "would_create", report["accounts"].first["status"]
        assert_equal "would_create", report["directories"].first["status"]
        assert_equal "would_create", report["keys"].first["status"]
        assert_nil report["keys"].first["message"]
        assert_equal "verified", report["roles"].first["status"]
        refute File.exist?(File.join(dir, "labs"))
        refute File.exist?(File.join(dir, "home"))
      end
    end

    def test_missing_manifest_raises_invalid_configuration_with_path
      Ace::Lab::Molecules::GrantResolver.stub :read_verified, nil do
        organism = Ace::Lab::Organisms::Prepare.new(
          manifest_path: "/etc/lab/ace-lab/install.yml", platform: "linux"
        )

        error = assert_raises(Ace::Lab::InvalidConfigurationError) { organism.call }

        assert_match(%r{/etc/lab/ace-lab/install\.yml not found}, error.message)
      end
    end

    def test_schema_invalid_manifest_raises_value_free
      Ace::Lab::Molecules::GrantResolver.stub :read_verified, YAML.dump("schema_version" => 9) do
        organism = Ace::Lab::Organisms::Prepare.new(platform: "linux")

        error = assert_raises(Ace::Lab::InvalidConfigurationError) { organism.call }

        assert_match(/schema_version must be 1/, error.message)
      end
    end

    def test_report_carries_fingerprint_but_never_private_key_material
      with_manifest do |organism, dir| # rubocop:disable Lint/UnusedBlockArgument
        report = organism.call

        rendered = JSON.generate(report)
        assert_match(/SHA256:/, rendered)
        refute_includes rendered, "OPENSSH PRIVATE KEY"
        private_path = File.join(dir, "home", "ace-worker", ".ssh", "id_ed25519")
        File.readlines(private_path).each do |line|
          next if line.strip.empty? || line.start_with?("-----")

          refute_includes rendered, line.strip
        end
      end
    end
  end
end
