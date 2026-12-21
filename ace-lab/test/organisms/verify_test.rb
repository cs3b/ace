# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/auto_toolchain"
require "shellwords"

module Organisms
  # Task 8xg.t.sbz.7.4 (L8.5): `ace-lab verify` proves the installed
  # lab is ready UNDER THE TARGET ACCOUNTS — accounts/login class,
  # directories, key pairs (fingerprint + modes + ownership), role
  # instruction readability, repository origin access, grant-based
  # project visibility, private+gitignored _overseer — read-only, from
  # the same artifacts install/resume derive truth from. These tests
  # use REAL molecules (install runs for real against a tmpdir lab;
  # only the trusted-read verification seam and the passwd seam are
  # stubbed, mirroring install_resume_test) and prove: a fresh install
  # verifies ready, a RESUMED install verifies with no hidden gaps,
  # and failures sit beside healthy data without hiding it or
  # blocking the remaining checks. The fixture lab is owned by the test
  # account: every test selects the project-bundle (auto) branch; the
  # installed branch (root-controlled projections, installed ace-nav
  # launcher) has its own explicit tests below.
  class VerifyTest < Minitest::Test
    include AutoToolchain

    class StubResolver
      def initialize(documents)
        @documents = documents
      end

      def read_verified(path)
        @documents[path]
      end
    end

    # Full lab fixture: one account, one directory, one key pair, one
    # file-path role (protocol roles need a resolvable workflow — see
    # the dedicated resolution tests below), two projects from a real
    # local origin, manifest grants for both projects.
    def with_lab(role_instructions: nil, extra_manifest: "")
      Dir.mktmpdir do |dir|
        origin = File.join(dir, "origin.git")
        `git init --bare #{origin.shellescape} >/dev/null 2>&1`
        skip "git unavailable" unless File.directory?(origin)

        home = File.join(dir, "home", "ace-worker")
        labs = File.join(dir, "labs")
        key_path = File.join(home, ".ssh", "id_ed25519")
        instructions = File.join(dir, "instructions.md")
        File.write(instructions, "# worker instructions\n")
        manifest_path = File.join(dir, "install.yml")
        auth_path = File.join(dir, "authorization.yml")
        role_instructions ||= instructions

        File.write(manifest_path, <<~YAML)
          ---
          schema_version: 1
          machine: lab01
          accounts:
            - username: ace-worker
              role: worker
              home: #{home}
          directories:
            - path: #{labs}
              owner: ace-worker
              mode: "0750"
          keys:
            - account: ace-worker
              path: #{key_path}
          roles:
            - id: worker
              account: ace-worker
              instructions: #{role_instructions}
          projects:
            - id: atlas
              path: #{labs}/atlas
              remote: #{origin}
            - id: borealis
              path: #{labs}/borealis
              remote: #{origin}
          grants:
            ace-overseer: [atlas, borealis]
          #{extra_manifest}
        YAML

        fixture = {
          "dir" => dir, "origin" => origin, "home" => home, "labs" => labs,
          "key" => key_path, "manifest" => manifest_path, "auth" => auth_path,
          "instructions" => instructions
        }
        yield fixture
      end
    end

    def passwd_entry(fixture, shell: "/bin/zsh")
      FakeEntry.new(name: "ace-worker", uid: Process.uid, gid: Process.gid,
        dir: fixture["home"], shell: shell)
    end

    def lookup_for(fixture, shell: "/bin/zsh")
      entry = passwd_entry(fixture, shell: shell)
      ->(name) { name == "ace-worker" ? entry : nil }
    end

    # install_run drives a REAL install as the fixture for these Verify
    # tests; each test then exercises the REAL Verify organism itself
    # (verify_run below). Install's own final verification stage would
    # run that same Verify a second time per test (~0.3s each), so it is
    # delegated away here. Install's real final-verify integration stays
    # covered in install_test.rb (real Verify injected) and
    # install_resume_test.rb.
    class DelegatedVerify
      def call
        {"ready" => true, "status" => "skipped",
         "message" => "verify_test runs the real Verify organism itself"}
      end
    end

    def install_run(fixture, lookup, real_verify: false)
      documents = {fixture["manifest"] => File.read(fixture["manifest"])}
      documents[fixture["auth"]] = File.read(fixture["auth"]) if File.exist?(fixture["auth"])
      Ace::Lab::Molecules::GrantResolver.stub :read_verified,
        ->(path) { documents.fetch(path) { File.file?(path) ? File.read(path) : nil } } do
        Ace::Lab::Organisms::Install.new(
          manifest_path: fixture["manifest"], account_lookup: lookup, platform: "linux",
          verify: real_verify ? nil : DelegatedVerify.new,
          grants: Ace::Lab::Molecules::GrantProvisioner.new(
            resolver: StubResolver.new(documents), authorization_path: fixture["auth"]
          )
        ).call
      end
    end

    def verify_run(fixture, lookup: lookup_for(fixture), nav_runner: nil)
      Ace::Lab::Molecules::GrantResolver.stub :read_verified,
        ->(path) { File.file?(path) ? File.read(path) : nil } do
        Ace::Lab::Organisms::Verify.new(
          manifest_path: fixture["manifest"], account_lookup: lookup,
          authorization_path: fixture["auth"], nav_runner: nav_runner, platform: "linux"
        ).call
      end
    end

    def check(report, section, index = 0)
      report["checks"][section][index]
    end

    def key_fingerprint(path)
      out = `ssh-keygen -lf #{path.shellescape} 2>/dev/null`
      out[/SHA256:[A-Za-z0-9+\/=]+/]
    end

    # --- happy paths --------------------------------------------------

    def test_fresh_install_verifies_ready_under_the_target_account
      with_lab do |fixture|
        install_run(fixture, lookup_for(fixture))

        report = verify_run(fixture)

        assert_equal true, report["ready"], report.inspect
        assert_equal 0, report["counts"]["fail"]
        assert_equal "pass", check(report, "accounts")["status"]
        assert_equal "pass", check(report, "directories")["status"]
        assert_equal "pass", check(report, "keys")["status"]
        assert_equal key_fingerprint("#{fixture["key"]}.pub"), check(report, "keys")["fingerprint"]
        assert_equal "pass", check(report, "roles")["status"]
        assert_equal "pass", check(report, "repositories")["status"]
        assert_equal fixture["origin"], check(report, "repositories")["origin"]
        assert_equal "pass", check(report, "grants", 1)["status"]
        assert_equal %w[atlas borealis], check(report, "grants", 1)["projects"]
        assert_equal "pass", check(report, "registry")["status"]
        assert_equal "pass", check(report, "overseer")["status"]
      end
    end

    def test_resumed_install_verifies_ready_with_no_hidden_gaps
      with_lab do |fixture|
        # crash cut: directories + keys + only atlas cloned, grants absent
        FileUtils.mkdir_p(fixture["labs"])
        File.chmod(0o750, fixture["labs"])
        ssh_dir = File.dirname(fixture["key"])
        FileUtils.mkdir_p(ssh_dir)
        File.chmod(0o700, ssh_dir)
        system("ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "ace-worker@lab01",
          "-f", fixture["key"], out: File::NULL, err: File::NULL)
        skip "ssh-keygen unavailable" unless File.file?(fixture["key"])
        `git clone -q #{fixture['origin'].shellescape} #{File.join(fixture['labs'], 'atlas').shellescape} >/dev/null 2>&1`

        report = install_run(fixture, lookup_for(fixture))
        assert_equal true, report["ok"]

        verify = verify_run(fixture)
        assert_equal true, verify["ready"], verify.inspect
        assert_equal 0, verify["counts"]["fail"]
      end
    end

    # --- failure beside healthy data ----------------------------------

    def test_wrong_private_key_mode_fails_only_the_key_check
      with_lab do |fixture|
        install_run(fixture, lookup_for(fixture))
        File.chmod(0o644, fixture["key"])

        report = verify_run(fixture)

        assert_equal false, report["ready"]
        key = check(report, "keys")
        assert_equal "fail", key["status"]
        assert_match(/mode is 0644 but 0600 is required/, key["reason"])
        # healthy data stays visible and passing
        assert_equal "pass", check(report, "accounts")["status"]
        assert_equal "pass", check(report, "roles")["status"]
        assert_equal "pass", check(report, "repositories")["status"]
        assert_equal "pass", check(report, "grants", 1)["status"]
      end
    end

    def test_swapped_public_key_fails_the_pair_usability_check
      with_lab do |fixture|
        install_run(fixture, lookup_for(fixture))
        # generate a different key and swap only the public half
        other = File.join(fixture["dir"], "other")
        system("ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", other,
          out: File::NULL, err: File::NULL)
        FileUtils.cp("#{other}.pub", "#{fixture["key"]}.pub")
        File.chmod(0o644, "#{fixture["key"]}.pub")

        report = verify_run(fixture)

        assert_equal "fail", check(report, "keys")["status"]
        assert_nil check(report, "keys")["fingerprint"]
        assert_match(/not usable/, check(report, "keys")["reason"])
        assert_equal false, report["ready"]
      end
    end

    def test_missing_instructions_file_fails_only_the_role_check
      with_lab do |fixture|
        # switch the role binding to the absolute instructions path
        manifest = File.read(fixture["manifest"]).gsub("wfi://lab/worker", fixture["instructions"])
        File.write(fixture["manifest"], manifest)
        install_run(fixture, lookup_for(fixture))
        File.delete(fixture["instructions"])

        report = verify_run(fixture)

        role = check(report, "roles")
        assert_equal "fail", role["status"]
        assert_match(/does not exist/, role["reason"])
        assert_equal "pass", check(report, "accounts")["status"]
        assert_equal "pass", check(report, "keys")["status"]
        assert_equal false, report["ready"]
      end
    end

    def test_missing_account_fails_account_and_dependent_checks
      with_lab do |fixture|
        install_run(fixture, lookup_for(fixture))
        missing = ->(_name) { nil }

        report = verify_run(fixture, lookup: missing)

        assert_equal "fail", check(report, "accounts")["status"]
        assert_match(/does not exist on this machine/, check(report, "accounts")["reason"])
        assert_equal "fail", check(report, "keys")["status"]
        assert_equal "fail", check(report, "roles")["status"]
        # project-level facts are independent of the passwd seam
        assert_equal "pass", check(report, "repositories")["status"]
        assert_equal "pass", check(report, "grants", 1)["status"]
        assert_equal false, report["ready"]
      end
    end

    def test_non_login_shell_blocks_readiness_under_the_target_account
      with_lab do |fixture|
        install_run(fixture, lookup_for(fixture))

        report = verify_run(fixture, lookup: lookup_for(fixture, shell: "/usr/sbin/nologin"))

        assert_equal "fail", check(report, "accounts")["status"]
        assert_match(/non-login shell/, check(report, "accounts")["reason"])
        assert_equal false, report["ready"]
      end
    end

    def test_missing_grants_document_fails_visibility_without_hiding_health
      with_lab do |fixture|
        install_run(fixture, lookup_for(fixture))
        File.delete(fixture["auth"])

        report = verify_run(fixture)

        document_check = report["checks"]["grants"].first
        assert_equal "fail", document_check["status"]
        assert_match(/is missing; no principal can see/, document_check["reason"])
        assert_equal "pass", check(report, "repositories")["status"]
        assert_equal "pass", check(report, "keys")["status"]
        assert_equal false, report["ready"]
      end
    end

    def test_partial_grants_fail_the_principal_with_the_missing_project
      with_lab do |fixture|
        install_run(fixture, lookup_for(fixture))
        document = YAML.load_file(fixture["auth"])
        document["principals"]["ace-overseer"]["projects"] = %w[atlas]
        File.write(fixture["auth"], YAML.dump(document))

        report = verify_run(fixture)

        principal = check(report, "grants", 1)
        assert_equal "fail", principal["status"]
        assert_match(/missing: borealis/, principal["reason"])
        assert_equal %w[atlas], principal["projects"]
        assert_equal "pass", check(report, "registry", 1)["status"]
        assert_equal false, report["ready"]
      end
    end

    def test_overseer_folder_not_gitignored_fails_the_overseer_check
      with_lab do |fixture|
        install_run(fixture, lookup_for(fixture))
        gitignore = File.join(fixture["labs"], "atlas", ".gitignore")
        File.write(gitignore, File.readlines(gitignore).reject { |l| l.include?("_overseer") }.join)

        report = verify_run(fixture)

        assert_equal "fail", check(report, "overseer")["status"]
        assert_match(/not ignored by Git/, check(report, "overseer")["reason"])
        assert_equal "pass", check(report, "overseer", 1)["status"]
        assert_equal false, report["ready"]
      end
    end

    def test_missing_registry_entry_fails_project_visibility
      with_lab do |fixture|
        install_run(fixture, lookup_for(fixture))
        registry = File.join(fixture["labs"], "atlas", ".ace", "lab", "config.yml")
        File.delete(registry)

        report = verify_run(fixture)

        assert_equal "fail", check(report, "registry")["status"]
        assert_match(/is missing; the project is not visible/, check(report, "registry")["reason"])
        assert_equal "pass", check(report, "registry", 1)["status"]
        assert_equal false, report["ready"]
      end
    end

    def test_network_remote_origin_is_reported_unknown_but_not_a_failure
      with_lab do |fixture|
        install_run(fixture, lookup_for(fixture))
        network = "git@forge.example:atlas/atlas.git"
        project = File.join(fixture["labs"], "atlas")
        system("git", "-C", project, "remote", "set-url", "origin", network,
          out: File::NULL, err: File::NULL)
        manifest = YAML.load_file(fixture["manifest"])
        manifest["projects"][0]["remote"] = network
        File.write(fixture["manifest"], YAML.dump(manifest))

        report = verify_run(fixture)

        repository = check(report, "repositories")
        assert_equal "unknown", repository["status"]
        assert_match(/is not a local-path remote; not probed/, repository["reason"])
        assert_equal 1, report["counts"]["unknown"]
        # unknown does not block readiness
        assert_equal true, report["ready"]
      end
    end

    def test_foreign_origin_mismatch_is_a_concrete_failure
      with_lab do |fixture|
        install_run(fixture, lookup_for(fixture))
        project = File.join(fixture["labs"], "atlas")
        system("git", "-C", project, "remote", "set-url", "origin",
          File.join(fixture["dir"], "elsewhere.git"), out: File::NULL, err: File::NULL)

        report = verify_run(fixture)

        repository = check(report, "repositories")
        assert_equal "fail", repository["status"]
        assert_match(/origin is '.*elsewhere\.git' but the manifest declares/, repository["reason"])
        assert_equal false, report["ready"]
      end
    end

    def test_unreachable_local_origin_is_a_concrete_failure
      with_lab do |fixture|
        install_run(fixture, lookup_for(fixture))
        Dir.children(fixture["origin"]).each { |entry| FileUtils.rm_rf(File.join(fixture["origin"], entry)) }

        report = verify_run(fixture)

        repository = check(report, "repositories")
        assert_equal "fail", repository["status"]
        assert_match(/is not reachable/, repository["reason"])
        assert_equal false, report["ready"]
      end
    end

    def test_read_only_verification_mutates_nothing
      with_lab do |fixture|
        install_run(fixture, lookup_for(fixture))
        key_inode = File.stat(fixture["key"]).ino
        auth_bytes = File.binread(fixture["auth"])
        registry_bytes = File.binread(File.join(fixture["labs"], "atlas", ".ace", "lab", "config.yml"))

        report = verify_run(fixture)

        assert_equal true, report["ready"]
        assert_equal key_inode, File.stat(fixture["key"]).ino
        assert_equal auth_bytes, File.binread(fixture["auth"])
        assert_equal registry_bytes,
          File.binread(File.join(fixture["labs"], "atlas", ".ace", "lab", "config.yml"))
      end
    end

    def test_dubious_ownership_refusal_is_reported_with_an_actionable_reason
      with_lab do |fixture|
        install_run(fixture, lookup_for(fixture))
        base = Ace::Lab::Organisms::Verify.new(
          manifest_path: fixture["manifest"], account_lookup: lookup_for(fixture),
          authorization_path: fixture["auth"], platform: "linux")
        runner = lambda do |argv|
          if argv.include?("rev-parse") || argv.include?("check-ignore")
            {"status" => "exit 128", "out" => "",
             "err" => "fatal: detected dubious ownership in repository at '...'"}
          else
            base.send(:run_argv, argv)
          end
        end

        report = nil
        Ace::Lab::Molecules::GrantResolver.stub :read_verified,
          ->(path) { File.file?(path) ? File.read(path) : nil } do
          report = Ace::Lab::Organisms::Verify.new(
            manifest_path: fixture["manifest"], account_lookup: lookup_for(fixture),
            authorization_path: fixture["auth"], platform: "linux", runner: runner
          ).call
        end

        repository = check(report, "repositories")
        assert_equal "fail", repository["status"]
        assert_match(/dubious ownership/, repository["reason"])
        assert_match(/safe\.directory/, repository["reason"])
        overseer = check(report, "overseer")
        assert_equal "fail", overseer["status"]
        assert_match(/dubious ownership/, overseer["reason"])
        assert_equal false, report["ready"]
      end
    end

    def test_untrusted_grants_document_fails_the_check_without_aborting
      with_lab do |fixture|
        install_run(fixture, lookup_for(fixture))

        report = nil
        Ace::Lab::Molecules::GrantResolver.stub :read_verified,
          ->(path) do
            raise Ace::Lab::InvalidConfigurationError, "ownership verification failed" if path == fixture["auth"]

            File.file?(path) ? File.read(path) : nil
          end do
          report = Ace::Lab::Organisms::Verify.new(
            manifest_path: fixture["manifest"], account_lookup: lookup_for(fixture),
            authorization_path: fixture["auth"], platform: "linux"
          ).call
        end

        document_check = report["checks"]["grants"].first
        assert_equal "fail", document_check["status"]
        assert_match(/failed verification: ownership verification failed/, document_check["reason"])
        # the failure never hides healthy data around it
        assert_equal "pass", check(report, "repositories")["status"]
        assert_equal false, report["ready"]
      end
    end
    # --- LAB-2: executor access, not installer access ------------------

    def test_project_behind_0700_ancestor_is_not_ready_for_a_different_executor
      with_lab do |fixture|
        assert install_run(fixture, lookup_for(fixture))["ok"]
        # a different target executor uid, and an installer-owned 0700
        # ancestor the executor cannot search
        other = FakeEntry.new(name: "ace-worker", uid: Process.uid + 10000,
          gid: Process.gid + 10000, dir: fixture["home"], shell: "/bin/sh")
        File.chmod(0o700, fixture["labs"])

        report = verify_run(fixture, lookup: ->(_) { other })

        refute report["ready"], "project behind installer-owned 0700 ancestor passed"
        repository = check(report, "repositories")
        assert_equal "fail", repository["status"]
        assert_match(/denies search permission to account 'ace-worker'/, repository["reason"])
        # healthy data stays visible (keys legitimately fail too: the
        # files are not owned by the declared account's uid)
        assert_equal "pass", check(report, "accounts")["status"]
      ensure
        File.chmod(0o750, fixture["labs"]) if fixture["labs"]
      end
    end

    def test_executor_without_write_access_to_the_project_is_not_ready
      with_lab do |fixture|
        assert install_run(fixture, lookup_for(fixture))["ok"]
        # the project directory itself is read+search only — even its
        # owner cannot create worktrees inside it
        File.chmod(0o555, File.join(fixture["labs"], "atlas"))
        other = FakeEntry.new(name: "ace-worker", uid: Process.uid,
          gid: Process.gid + 10000, dir: fixture["home"], shell: "/bin/sh")

        report = verify_run(fixture, lookup: ->(_) { other })

        repository = check(report, "repositories")
        assert_equal "fail", repository["status"]
        assert_match(/denies read\/write\/search permission/, repository["reason"])
        assert_equal false, report["ready"]
        # the writable sibling project passes its own check — failure
        # never hides healthy data elsewhere in the report
        assert_equal "pass", check(report, "repositories", 1)["status"]
        assert_equal "pass", check(report, "accounts")["status"]
      ensure
        File.chmod(0o755, File.join(fixture["labs"], "atlas")) if fixture["labs"]
      end
    end

    # --- LAB-4: protocol roles must actually resolve --------------------

    def test_protocol_role_that_resolves_passes
      with_lab(role_instructions: "wfi://lab/worker") do |fixture|
        install_run(fixture, lookup_for(fixture))
        nav = ->(argv, _cwd) { {"status" => "ok", "out" => "#{fixture['instructions']}\n", "err" => ""} }

        report = verify_run(fixture, nav_runner: nav)

        assert_equal "pass", check(report, "roles")["status"]
        assert_equal true, report["ready"]
      end
    end

    def test_nonexistent_protocol_role_cannot_be_ready
      with_lab(role_instructions: "wfi://does-not-exist/not-a-role") do |fixture|
        install_run(fixture, lookup_for(fixture))
        nav = ->(argv, _cwd) { {"status" => "1", "out" => "", "err" => "Resource not found: wfi://does-not-exist/not-a-role\n"} }

        report = verify_run(fixture, nav_runner: nav)

        role = check(report, "roles")
        assert_equal "fail", role["status"]
        assert_match(/do not resolve through ace-nav/, role["reason"])
        assert_equal false, report["ready"]
        # failure beside healthy data
        assert_equal "pass", check(report, "accounts")["status"]
        assert_equal "pass", check(report, "repositories")["status"]
      end
    end

    def test_missing_resolver_reports_unknown_without_blocking
      with_lab(role_instructions: "wfi://lab/worker") do |fixture|
        install_run(fixture, lookup_for(fixture))
        nav = ->(_argv, _cwd) { {"status" => "enoent", "out" => "", "err" => ""} }

        report = verify_run(fixture, nav_runner: nav)

        assert_equal "unknown", check(report, "roles")["status"]
        assert_equal true, report["ready"], "an unavailable resolver must not block offline"
      end
    end

    def test_nonexistent_protocol_role_fails_with_the_real_resolver
      with_lab(role_instructions: "wfi://does-not-exist/not-a-role") do |fixture|
        install_run(fixture, lookup_for(fixture))
        nav_available = system("ace-nav", "version", out: File::NULL, err: File::NULL)
        skip "ace-nav unavailable" unless nav_available

        report = verify_run(fixture)

        refute report["ready"], "Nonexistent role accepted: #{report['checks']['roles'].inspect}"
        assert_equal "fail", check(report, "roles")["status"]
      end
    end

    # --- LAB-3: tools and adapters block readiness ----------------------

    def test_missing_required_tool_fails_only_the_tool_check
      with_lab(extra_manifest: "tools:\n  - git\n  - definitely-not-a-lab-tool-xyz") do |fixture|
        install_run(fixture, lookup_for(fixture))

        report = verify_run(fixture)

        assert_equal false, report["ready"]
        assert_equal "pass", report["checks"]["tools"].first["status"]
        missing = report["checks"]["tools"].last
        assert_equal "definitely-not-a-lab-tool-xyz", missing["tool"]
        assert_equal "fail", missing["status"]
        assert_match(/is not available/, missing["reason"])
        assert_equal "pass", check(report, "repositories")["status"]
      end
    end

    def test_broken_adapter_command_blocks_readiness_with_a_classified_failure
      with_lab(extra_manifest: "adapters:\n  - id: hermes\n    kind: communication\n    command: not-an-adapter-binary-xyz") do |fixture|
        install_run(fixture, lookup_for(fixture))

        report = verify_run(fixture)

        assert_equal false, report["ready"]
        adapter = check(report, "adapters")
        assert_equal "fail", adapter["status"]
        assert_match(/command 'not-an-adapter-binary-xyz' is not available/, adapter["reason"])
        assert_equal "pass", check(report, "accounts")["status"]
      end
    end

    def test_configured_adapter_without_a_command_passes_without_network_calls
      with_lab(extra_manifest: "adapters:\n  - id: hermes\n    kind: hitl\n    config:\n      queue: lab01") do |fixture|
        install_run(fixture, lookup_for(fixture))

        report = verify_run(fixture)

        adapter = check(report, "adapters")
        assert_equal "pass", adapter["status"]
        assert_equal true, report["ready"], report.inspect
      end
    end

    def test_install_reports_declarations_and_diagnostics_are_explicit
      with_lab(extra_manifest: "tools:\n  - git\nadapters:\n  - id: hermes\n    kind: communication\n    command: git") do |fixture|
        report = install_run(fixture, lookup_for(fixture), real_verify: true)

        assert report["ok"], report["verify"].inspect
        assert_equal %w[hermes], report["adapters"].map { |a| a["id"] }
        assert_equal %w[git], report["tools"]
        assert_equal "not_run", report["verify"]["status"]
        assert_equal true, verify_run(fixture)["ready"]
        assert_equal "pass", verify_run(fixture)["checks"]["adapters"].first["status"]
        assert_equal "pass", verify_run(fixture)["checks"]["tools"].first["status"]
      end
    end

    def test_missing_tool_is_reported_by_explicit_verify
      with_lab(extra_manifest: "tools:\n  - definitely-not-a-lab-tool-xyz") do |fixture|
        report = install_run(fixture, lookup_for(fixture), real_verify: true)

        assert report["ok"], "installation must not run diagnostic tools"
        assert_equal false, verify_run(fixture)["ready"]
        assert_equal "fail", verify_run(fixture)["checks"]["tools"].first["status"]
      end
    end

    # The default macOS tmpdir lives behind a 0700 per-user folder a
    # different-uid executor cannot search; the FINAL-LAB3 reproduction
    # needs publicly searchable ancestors (/tmp).
    def with_public_lab(**args, &block)
      Dir.stub(:tmpdir, "/tmp") { with_lab(**args, &block) }
    end

    # --- FINAL-LAB2: declared HITL adapters must be usable installed
    # configuration, not just schema-checked declarations --------------

    def test_hitl_adapter_declarations_become_runtime_routes_in_every_project
      with_lab(extra_manifest: "adapters:\n  - id: console\n    kind: hitl\n    config:\n      runtime: tmux") do |fixture|
        report = install_run(fixture, lookup_for(fixture), real_verify: true)

        assert report["ok"], report["verify"].inspect
        %w[atlas borealis].each do |project|
          path = File.join(fixture["labs"], project, ".ace", "hitl", "config.yml")
          assert File.file?(path), "#{path} missing"
          document = YAML.safe_load_file(path)
          assert_equal [{"adapter" => "console", "runtime" => "tmux"}],
            document.dig("hitl", "adapters", "routes")
          assert_equal "pass", verify_run(fixture)["checks"]["adapters"].first["status"]
        end
      end
    end

    def test_missing_hitl_route_configuration_blocks_readiness
      with_lab(extra_manifest: "adapters:\n  - id: console\n    kind: hitl\n    config: {}") do |fixture|
        assert install_run(fixture, lookup_for(fixture))["ok"]
        File.delete(File.join(fixture["labs"], "atlas", ".ace", "hitl", "config.yml"))

        report = verify_run(fixture)

        assert_equal false, report["ready"]
        adapter = check(report, "adapters")
        assert_equal "fail", adapter["status"]
        assert_match(/no HITL adapter routes are configured/, adapter["reason"])
        assert_match(/project 'atlas'/, adapter["reason"])
        # failure beside healthy data
        assert_equal "pass", check(report, "accounts")["status"]
        assert_equal "pass", check(report, "repositories")["status"]
      end
    end

    def test_hitl_route_configuration_that_violates_the_runtime_contract_fails
      with_lab(extra_manifest: "adapters:\n  - id: console\n    kind: hitl\n    config: {}") do |fixture|
        assert install_run(fixture, lookup_for(fixture))["ok"]
        path = File.join(fixture["labs"], "atlas", ".ace", "hitl", "config.yml")
        File.write(path, YAML.dump({"hitl" => {"adapters" => {"routes" => [{"route" => "stray"}]}}}))

        report = verify_run(fixture)

        assert_equal false, report["ready"]
        adapter = check(report, "adapters")
        assert_equal "fail", adapter["status"]
        assert_match(/missing required 'adapter'/, adapter["reason"])
      end
    end

    # --- FINAL-LAB3: tool availability is judged for the target
    # executor, never for the installing account alone ---------------

    def test_installer_only_executable_tool_is_not_ready_for_the_target_executor
      with_public_lab do |fixture|
        assert install_run(fixture, lookup_for(fixture))["ok"]
        tool = File.join(fixture["dir"], "installer-tool")
        File.write(tool, "#!/bin/sh\nexit 0\n")
        File.chmod(0o700, tool)
        document = YAML.safe_load_file(fixture["manifest"])
        document["tools"] = [tool]
        document["keys"] = []
        document["directories"] = []
        File.chmod(0o755, fixture["dir"])
        File.chmod(0o755, fixture["labs"])
        %w[atlas borealis].each { |project| File.chmod(0o777, File.join(fixture["labs"], project)) }
        File.write(fixture["manifest"], YAML.dump(document))
        entry = FakeEntry.new(name: "ace-worker", uid: Process.uid + 20000, gid: Process.gid,
          dir: fixture["home"], shell: "/bin/sh")

        report = verify_run(fixture, lookup: ->(_) { entry })

        refute report["ready"], "installer-only executable passed as ready: #{report['checks']['tools'].inspect}"
        tool_check = report["checks"]["tools"].first
        assert_equal "fail", tool_check["status"]
        assert_match(/denies execute permission to account 'ace-worker'/, tool_check["reason"])
        # every other check still passes for the different-uid executor
        assert_equal "pass", check(report, "accounts")["status"]
        assert_equal "pass", check(report, "repositories")["status"]
      end
    end

    # --- LAB-6: malformed registry is a classified per-project failure --

    def test_malformed_registry_must_report_failure_without_killing_the_report
      with_lab do |fixture|
        assert install_run(fixture, lookup_for(fixture))["ok"]
        path = File.join(fixture["labs"], "atlas", ".ace/lab/config.yml")
        File.write(path, "schema_version: 1\ntopology: invalid\n")

        report = verify_run(fixture)

        refute report["ready"]
        assert_equal "fail", check(report, "registry")["status"]
        assert_match(/is not a valid lab configuration/, check(report, "registry")["reason"])
        # the sibling project and the other checks survive
        assert_equal "pass", check(report, "registry", 1)["status"]
        assert_equal "pass", check(report, "accounts")["status"]
        assert_equal "pass", check(report, "repositories")["status"]
      end
    end

    # --- gad.2: declared gem set blocks readiness -----------------------

    def gemset_manifest(gem_home, name = "ace-lab-probe", version = "0.13.0")
      <<~YAML
        gemset:
          gem_home: #{gem_home}
          gems:
            - name: #{name}
              version: #{version}
      YAML
    end

    def test_installed_declared_gem_set_passes_and_a_fresh_install_verifies_ready
      Dir.mktmpdir do |gemdir|
        gem_home = build_and_install_gem(gemdir, "ace-lab-probe", "0.13.0")

        with_lab(extra_manifest: gemset_manifest(gem_home)) do |fixture|
          install_report = with_local_gem_source(gem_home) { install_run(fixture, lookup_for(fixture), real_verify: true) }
          assert_equal true, install_report["ok"], install_report["verify"].inspect
          assert_equal "installed", install_report["prepare"]["gems"].first["status"]

          report = verify_run(fixture)

          assert_equal true, report["ready"], report.inspect
          gem_check = check(report, "gems")
          assert_equal "pass", gem_check["status"]
          assert_equal "ace-lab-probe", gem_check["gem"]
          assert_equal gem_home, gem_check["gem_home"]
        end
      end
    end

    def test_gem_verification_reuses_shared_probes_only_within_a_pass
      Dir.mktmpdir do |gem_home|
        calls = Hash.new(0)
        missing_shared = false
        runner = lambda do |argv|
          index = argv.index("gem")
          command, name = argv[index + 1, 2]
          calls[[command, name]] += 1
          out = case command
          when "list"
            name == "shared" && missing_shared ? "" : "#{name} (1.0.0)\n"
          when "dependency"
            name == "shared" ? "Gem shared-1.0.0\n" : "Gem #{name}-1.0.0\n  shared (>= 0, runtime)\n"
          else
            raise "unexpected command #{argv.inspect}"
          end
          {"status" => "ok", "out" => out, "err" => ""}
        end
        verifier = Ace::Lab::Organisms::Verify.new(runner: runner)
        manifest = {"gemset" => {"gem_home" => gem_home, "gems" => [
          {"name" => "first", "version" => "1.0.0"}, {"name" => "second", "version" => "1.0.0"}
        ]}}
        first = verifier.send(:check_gems, manifest)
        assert_equal ["pass", "pass"], first.map { |row| row["status"] }
        assert_equal 1, calls[["list", "shared"]]
        assert_equal 1, calls[["list", "first"]], "presence and version checks must reuse the same probe"
        assert_equal 1, calls[["dependency", "shared"]]
        missing_shared = true
        second = verifier.send(:check_gems, manifest)
        assert_equal ["fail", "fail"], second.map { |row| row["status"] }
        assert_equal 2, calls[["list", "shared"]], "the next verification must probe again"
      end
    end

    def test_missing_gem_runtime_fails_every_declared_gem
      Dir.mktmpdir do |gemdir|
        gem_home = File.join(gemdir, "absent-runtime")

        with_lab(extra_manifest: gemset_manifest(gem_home)) do |fixture|
          install_report = install_run(fixture, lookup_for(fixture))
          assert_equal false, install_report["ok"], "missing runtime must block install success"

          report = verify_run(fixture)

          assert_equal false, report["ready"]
          gem_check = check(report, "gems")
          assert_equal "fail", gem_check["status"]
          assert_match(/gem runtime '#{gem_home}' is missing; rerun ace-lab install/, gem_check["reason"])
        end
      end
    end

    def test_missing_declared_gem_in_an_existing_runtime_fails_the_check
      Dir.mktmpdir do |gemdir|
        gem_home = File.join(gemdir, "runtime")
        FileUtils.mkdir_p(gem_home)

        with_lab do |fixture|
          assert install_run(fixture, lookup_for(fixture))["ok"]
          # the gemset declaration arrives after a converged install:
          # the declared gem is missing while every other check stays
          # healthy (failure beside healthy data)
          document = YAML.safe_load_file(fixture["manifest"])
          document["gemset"] = {"gem_home" => gem_home,
            "gems" => [{"name" => "ace-lab-probe", "version" => "0.13.0"}]}
          File.write(fixture["manifest"], YAML.dump(document))

          report = verify_run(fixture)

          assert_equal false, report["ready"]
          gem_check = check(report, "gems")
          assert_equal "fail", gem_check["status"]
          assert_match(/gem 'ace-lab-probe' is not installed in gem runtime '#{gem_home}'; rerun ace-lab install/,
            gem_check["reason"])
          assert_equal "pass", check(report, "accounts")["status"]
          assert_equal "pass", check(report, "repositories")["status"]
        end
      end
    end

    def test_gem_installed_at_a_different_version_fails_with_the_found_versions
      Dir.mktmpdir do |gemdir|
        gem_home = build_and_install_gem(gemdir, "ace-lab-probe", "0.12.0")

        with_lab(extra_manifest: gemset_manifest(gem_home, "ace-lab-probe", "0.13.0")) do |fixture|
          report = verify_run(fixture)

          assert_equal false, report["ready"]
          gem_check = check(report, "gems")
          assert_equal "fail", gem_check["status"]
          assert_match(/is installed as 0\.12\.0 in '#{gem_home}' but the manifest declares 0\.13\.0/,
            gem_check["reason"])
        end
      end
    end

    # 8xs.t.pu0.0: a gem whose version figures in `gem list` but whose
    # transitive runtime dependency is missing is NOT ready.
    def test_missing_transitive_dependency_blocks_readiness_even_when_gem_listed
      Dir.mktmpdir do |gemdir|
        gem_home = build_and_install_gem(gemdir, "ace-lab-probe", "0.13.0",
          dependencies: {"lab-missing-dep" => ">= 0"}, ignore_dependencies: true)

        with_lab(extra_manifest: gemset_manifest(gem_home, "ace-lab-probe", "0.13.0")) do |fixture|
          report = verify_run(fixture)

          assert_equal false, report["ready"]
          gem_check = check(report, "gems")
          assert_equal "fail", gem_check["status"]
          assert_match(/dependency 'lab-missing-dep \(>= 0\)'.*not satisfied/, gem_check["reason"])
        end
      end
    end

    # 8xs.t.pu0.0: a newer version beside the declared one would win
    # activation and take over the CLI — not ready.
    def test_newer_version_beside_the_declared_one_blocks_readiness
      Dir.mktmpdir do |gemdir|
        gem_home = build_and_install_gem(gemdir, "ace-lab-probe", "0.13.0")
        build_and_install_gem(gemdir, "ace-lab-probe", "0.14.0")

        with_lab(extra_manifest: gemset_manifest(gem_home, "ace-lab-probe", "0.13.0")) do |fixture|
          report = verify_run(fixture)

          assert_equal false, report["ready"]
          gem_check = check(report, "gems")
          assert_equal "fail", gem_check["status"]
          assert_match(/newer version\(s\) 0\.14\.0 beside the declared 0\.13\.0.*take over CLI activation/,
            gem_check["reason"])
        end
      end
    end

    # 8xs.t.pu0.0: declared extension projections are re-derived from
    # the installed gem tree and the projection receipt.
    def extension_manifest(gem_home, target)
      <<~YAML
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
    end

    def test_missing_extension_source_is_a_classified_failure
      Dir.mktmpdir do |dir|
        reason = Ace::Lab::Organisms::Verify.new.send(:extension_reason,
          {"gem" => "missing", "path" => File.join(dir, "extensions"), "account" => "worker"},
          {"version" => "0.1.0"}, dir, nil)
        assert_match(/not installed/, reason)
      end
    end

    def test_malformed_extension_receipt_is_a_classified_failure
      Dir.mktmpdir do |dir|
        source = File.join(dir, "gems", "wake-0.1.0", "handbook", "extensions", "wake")
        FileUtils.mkdir_p(source)
        File.write(File.join(source, "index.js"), "entry")
        target = File.join(dir, "extensions")
        FileUtils.mkdir_p(target)
        File.write(File.join(target, ".ace-lab-extension-projection.json"), JSON.generate({"gem" => "wake", "version" => "0.1.0", "files" => "invalid"}))
        reason = Ace::Lab::Organisms::Verify.new.send(:extension_reason,
          {"gem" => "wake", "path" => target, "account" => "worker"}, {"version" => "0.1.0"}, dir, nil)
        assert_match(/invalid files/, reason)
      end
    end

    def test_projection_directory_must_be_traversable_for_the_declared_account
      Dir.mktmpdir do |dir|
        source = File.join(dir, "gems", "wake-0.1.0", "handbook", "extensions", "wake")
        FileUtils.mkdir_p(source)
        File.write(File.join(source, "index.js"), "entry")
        target = File.join(dir, "extensions")
        entry = {"gem" => "wake", "path" => target, "account" => "worker"}
        gem = {"name" => "wake", "version" => "0.1.0"}
        Ace::Lab::Molecules::ExtensionProvisioner.new(gem_home: dir).call(extensions: [entry], gems: [gem])
        File.chmod(0o700, target)
        reason = Ace::Lab::Organisms::Verify.new.send(:extension_reason, entry, gem, dir, nil)
        assert_match(/not traversable/, reason)
        Ace::Lab::Molecules::ExtensionProvisioner.new(gem_home: dir).call(extensions: [entry], gems: [gem])
        assert_equal 0o755, File.stat(target).mode & 0o777
      end
    end

    def test_extension_projection_check_fails_without_a_receipt_and_passes_after_projection
      Dir.mktmpdir do |gemdir|
        gem_home = File.join(gemdir, "runtime")
        source = File.join(gem_home, "gems", "ace-wake-probe-0.1.0", "handbook", "extensions")
        FileUtils.mkdir_p(File.join(source, "ace-wake-probe"))
        File.write(File.join(source, "ace-wake-probe", "index.js"), "// entry\n")
        target = File.join(gemdir, "pi-extensions")

        with_lab(extra_manifest: extension_manifest(gem_home, target)) do |fixture|
          before = verify_run(fixture)
          assert_equal false, before["ready"]
          ext_check = check(before, "extensions")
          assert_equal "fail", ext_check["status"]
          assert_match(/receipt .* is missing; rerun ace-lab install/, ext_check["reason"])

          Ace::Lab::Molecules::ExtensionProvisioner.new(gem_home: gem_home).call(
            extensions: [{"gem" => "ace-wake-probe", "path" => target, "account" => "ace-worker"}],
            gems: [{"name" => "ace-wake-probe", "version" => "0.1.0"}]
          )

          after = verify_run(fixture)
          assert_equal "pass", check(after, "extensions")["status"]
        end
      end
    end

    def test_extension_projection_version_mismatch_blocks_readiness
      Dir.mktmpdir do |gemdir|
        gem_home = File.join(gemdir, "runtime")
        %w[0.1.0 0.2.0].each do |probe_version|
          source = File.join(gem_home, "gems", "ace-wake-probe-#{probe_version}", "handbook", "extensions")
          FileUtils.mkdir_p(File.join(source, "ace-wake-probe"))
          File.write(File.join(source, "ace-wake-probe", "index.js"), "// entry #{probe_version}\n")
        end
        target = File.join(gemdir, "pi-extensions")

        with_lab(extra_manifest: extension_manifest(gem_home, target)) do |fixture|
          Ace::Lab::Molecules::ExtensionProvisioner.new(gem_home: gem_home).call(
            extensions: [{"gem" => "ace-wake-probe", "path" => target, "account" => "ace-worker"}],
            gems: [{"name" => "ace-wake-probe", "version" => "0.1.0"}]
          )
          # the manifest now declares a newer version than projected
          document = YAML.safe_load_file(fixture["manifest"])
          document["gemset"]["gems"].first["version"] = "0.2.0"
          File.write(fixture["manifest"], YAML.dump(document))

          report = verify_run(fixture)
          ext_check = check(report, "extensions")
          assert_equal "fail", ext_check["status"]
          assert_match(/was projected from 'ace-wake-probe 0\.1\.0' but the manifest declares 'ace-wake-probe 0\.2\.0'/,
            ext_check["reason"])
        end
      end
    end

    def test_installed_extension_verification_refuses_unprotected_path_before_reading_receipt
      previous = ENV["ACE_TOOLCHAIN"]
      Dir.mktmpdir do |dir|
        gem_home = File.join(dir, "runtime")
        source = File.join(gem_home, "gems", "ace-wake-probe-0.1.0", "handbook", "extensions", "ace-wake-probe")
        FileUtils.mkdir_p(source)
        File.write(File.join(source, "index.js"), "// entry\n")
        target = File.join(dir, "extensions")
        FileUtils.mkdir_p(target)
        File.write(File.join(target, ".ace-lab-extension-projection.json"), "not-json")
        ENV["ACE_TOOLCHAIN"] = "installed"
        reason = Ace::Lab::Organisms::Verify.new.send(:extension_reason,
          {"gem" => "ace-wake-probe", "path" => target, "account" => "ace-worker"},
          {"name" => "ace-wake-probe", "version" => "0.1.0"}, gem_home, nil)
        assert_match(/not root-controlled/, reason)
        refute_match(/not valid JSON/, reason)
      end
    ensure
      previous.nil? ? ENV.delete("ACE_TOOLCHAIN") : ENV["ACE_TOOLCHAIN"] = previous
    end

    def test_manifest_without_gemset_reports_no_gem_checks
      with_lab do |fixture|
        assert install_run(fixture, lookup_for(fixture))["ok"]

        report = verify_run(fixture)

        assert_equal true, report["ready"]
        assert_empty report["checks"]["gems"]
      end
    end

    # 8xth38bv: projected extension files must grant the DECLARED
    # account read — judged stat-based (mode bits), never by running
    # as the declared account.
    def test_extension_projection_unreadable_for_declared_account_blocks_readiness
      Dir.mktmpdir do |gemdir|
        gem_home = File.join(gemdir, "runtime")
        source = File.join(gem_home, "gems", "ace-wake-probe-0.1.0", "handbook", "extensions")
        FileUtils.mkdir_p(File.join(source, "ace-wake-probe"))
        File.write(File.join(source, "ace-wake-probe", "index.js"), "// entry\n")
        target = File.join(gemdir, "pi-extensions")

        with_lab(extra_manifest: extension_manifest(gem_home, target)) do |fixture|
          Ace::Lab::Molecules::ExtensionProvisioner.new(gem_home: gem_home).call(
            extensions: [{"gem" => "ace-wake-probe", "path" => target, "account" => "ace-worker"}],
            gems: [{"name" => "ace-wake-probe", "version" => "0.1.0"}]
          )
          # owner-only read, and the declared account is NOT the owner
          # (verify must judge from the mode bits, not its own uid)
          foreign = FakeEntry.new(name: "ace-worker", uid: Process.uid + 99, gid: Process.gid,
            dir: fixture["home"], shell: "/bin/zsh")
          FileUtils.chmod(0o600, File.join(target, "ace-wake-probe", "index.js"))

          report = verify_run(fixture, lookup: ->(name) { name == "ace-worker" ? foreign : nil })

          ext_check = check(report, "extensions")
          assert_equal "fail", ext_check["status"]
          assert_match(/is not readable by the declared account 'ace-worker'/, ext_check["reason"])
        end
      end
    end

    # 8xth38bt: a projection destination that escapes the extensions
    # directory through a symlinked component fails the check before
    # any content comparison.
    def test_extension_projection_symlink_escape_blocks_readiness
      Dir.mktmpdir do |gemdir|
        gem_home = File.join(gemdir, "runtime")
        source = File.join(gem_home, "gems", "ace-wake-probe-0.1.0", "handbook", "extensions")
        FileUtils.mkdir_p(File.join(source, "ace-wake-probe"))
        File.write(File.join(source, "ace-wake-probe", "index.js"), "// entry\n")
        target = File.join(gemdir, "pi-extensions")

        with_lab(extra_manifest: extension_manifest(gem_home, target)) do |fixture|
          Ace::Lab::Molecules::ExtensionProvisioner.new(gem_home: gem_home).call(
            extensions: [{"gem" => "ace-wake-probe", "path" => target, "account" => "ace-worker"}],
            gems: [{"name" => "ace-wake-probe", "version" => "0.1.0"}]
          )
          FileUtils.rm_rf(File.join(target, "ace-wake-probe"))
          File.symlink(source, File.join(target, "ace-wake-probe")) # same content, escapes anyway

          report = verify_run(fixture)
          ext_check = check(report, "extensions")
          assert_equal "fail", ext_check["status"]
          assert_match(/symlinked path component would escape the projection directory/, ext_check["reason"])
        end
      end
    end

    # 8xth38bz: an unreadable receipt (EACCES) degrades to a classified
    # verify failure, never a crash.
    def test_extension_projection_unreadable_receipt_is_a_classified_failure
      Dir.mktmpdir do |gemdir|
        gem_home = File.join(gemdir, "runtime")
        source = File.join(gem_home, "gems", "ace-wake-probe-0.1.0", "handbook", "extensions")
        FileUtils.mkdir_p(File.join(source, "ace-wake-probe"))
        File.write(File.join(source, "ace-wake-probe", "index.js"), "// entry\n")
        target = File.join(gemdir, "pi-extensions")

        with_lab(extra_manifest: extension_manifest(gem_home, target)) do |fixture|
          Ace::Lab::Molecules::ExtensionProvisioner.new(gem_home: gem_home).call(
            extensions: [{"gem" => "ace-wake-probe", "path" => target, "account" => "ace-worker"}],
            gems: [{"name" => "ace-wake-probe", "version" => "0.1.0"}]
          )
          FileUtils.chmod(0o000, File.join(target,
            Ace::Lab::Molecules::ExtensionProvisioner::RECEIPT_NAME))

          report = verify_run(fixture)
          ext_check = check(report, "extensions")
          assert_equal "fail", ext_check["status"]
          assert_match(/receipt .* is not readable/, ext_check["reason"])
        end
      end
    end

    def test_gem_probe_without_gem_executable_is_unknown_and_does_not_block
      Dir.mktmpdir do |dir|
        gem_home = File.join(dir, "runtime")
        FileUtils.mkdir_p(gem_home)
        organism = Ace::Lab::Organisms::Verify.new(
          runner: ->(_argv) { {"status" => "enoent", "out" => "", "err" => ""} }
        )

        gemset = {"gem_home" => gem_home, "gems" => [{"name" => "ace-lab-probe", "version" => "0.13.0"}]}
        checks = organism.send(:check_gems, {"gemset" => gemset})

        assert_equal "unknown", checks.first["status"]
        assert_match(/gem not found in PATH/, checks.first["reason"])
      end
    end
  end
end

# --- review round 2: probe posture under unset PATH, root nav trust ----

# The nav resolution tests select their branch explicitly (ENV or stubbed
# Toolchain seams); the binstub-posture test below is written for the
# project-bundle (auto) branch.
class VerifyProbeTest < Minitest::Test
  include AutoToolchain

  def test_route_failure_is_not_masked_by_unset_path
    manifest = {
      "projects" => [{"id" => "atlas", "path" => "/nonexistent/atlas", "remote" => nil}],
      "adapters" => [{"id" => "console", "kind" => "hitl", "command" => "git",
                      "config" => {"adapter" => "console"}}]
    }
    old = ENV["PATH"]
    ENV["PATH"] = ""
    begin
      adapters = organism.send(:check_adapters, manifest)
      assert_equal "fail", adapters.first["status"], adapters.inspect
      assert_match(/no HITL adapter routes are configured/, adapters.first["reason"].to_s)
      refute_match(/PATH is unset/, adapters.first["reason"].to_s)
    ensure
      ENV["PATH"] = old
    end
  end

  def organism
    Ace::Lab::Organisms::Verify.new
  end

  def test_unset_path_makes_tool_and_adapter_probes_unknown_not_failed
    old = ENV["PATH"]
    ENV["PATH"] = ""
    begin
      tools = organism.send(:check_tools, {"tools" => %w[git]})
      assert_equal 1, tools.length
      assert_equal "unknown", tools.first["status"], tools.inspect
      assert_match(/PATH is unset/, tools.first["reason"])

      adapters = organism.send(:check_adapters,
        {"adapters" => [{"id" => "hermes", "kind" => "communication",
                         "config" => {}, "command" => "git"}]})
      assert_equal "unknown", adapters.first["status"], adapters.inspect
      assert_match(/PATH is unset/, adapters.first["reason"])
    ensure
      ENV["PATH"] = old
    end
  end

  def test_path_probe_is_tristate
    old = ENV["PATH"]
    ENV["PATH"] = ""
    begin
      assert_equal :unknown, organism.send(:availability_probe, "git", []).first
    ensure
      ENV["PATH"] = old
    end
    assert_equal :pass, organism.send(:availability_probe, "git", []).first
    assert_equal :fail, organism.send(:availability_probe, "definitely-not-a-lab-tool-xyz", []).first
  end

  def test_installed_mode_resolves_nav_from_the_installed_toolchain
    require "ace/support/cli/toolchain"
    verify = Ace::Lab::Organisms::Verify.new
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "bin"))
      binstub = File.join(dir, "bin", "ace-nav")
      FileUtils.touch(binstub)
      File.chmod(0o755, binstub)
      toolchain = Ace::Support::Cli::Toolchain
      toolchain.stub(:installed?, true) do
        toolchain.stub(:executable, ->(name) { "/installed/bin/#{name}" }) do
          [501, 0].each do |uid|
            Process.stub(:uid, uid) do
              assert_equal "/installed/bin/ace-nav", verify.send(:nav_binary, dir)
            end
          end
        end
      end
    end
  end

  def test_missing_installed_nav_is_a_readiness_failure
    require "ace/support/cli/toolchain"
    toolchain = Ace::Support::Cli::Toolchain
    missing = ->(_name) { raise toolchain::Error, "installed ace-nav unavailable" }
    toolchain.stub(:installed?, true) do
      toolchain.stub(:executable, missing) do
        status, reason = Ace::Lab::Organisms::Verify.new.send(:protocol_resolution,
          "wfi://assign/work", {"projects" => [{"path" => "/project"}]})
        assert_equal "fail", status
        assert_match(/ACE toolchain error/, reason)
      end
    end
  end

  def test_installed_nav_subprocess_does_not_inherit_checkout_ruby_injection
    require "rbconfig"
    previous = ENV.to_h.slice("ACE_TOOLCHAIN", "BUNDLE_GEMFILE", "RUBYOPT", "RUBYLIB")
    ENV["ACE_TOOLCHAIN"] = "installed"
    ENV["BUNDLE_GEMFILE"] = "/project/Gemfile"
    ENV["RUBYOPT"] = "-r/project/injected.rb"
    ENV["RUBYLIB"] = "/project/lib"
    script = 'require "json"; puts JSON.generate(ENV.to_h.slice("ACE_TOOLCHAIN", "BUNDLE_GEMFILE", "RUBYOPT", "RUBYLIB"))'
    result = Ace::Lab::Organisms::Verify.new.send(:run_nav, [RbConfig.ruby, "-e", script], Dir.pwd)
    assert_equal "ok", result["status"]
    assert_equal({"ACE_TOOLCHAIN" => "installed"}, JSON.parse(result["out"]))
  ensure
    %w[ACE_TOOLCHAIN BUNDLE_GEMFILE RUBYOPT RUBYLIB].each { |key| ENV.delete(key) }
    previous&.each { |key, value| ENV[key] = value }
  end

  def test_target_runtime_nav_ignores_project_binstub_and_sparse_shell_context
    keys = %w[PATH ACE_TOOLCHAIN BUNDLE_GEMFILE RUBYOPT RUBYLIB]
    previous = ENV.to_h.slice(*keys)
    ENV["PATH"] = "/usr/bin:/bin"
    ENV["ACE_TOOLCHAIN"] = "auto"
    ENV["BUNDLE_GEMFILE"] = "/untrusted/Gemfile"
    ENV["RUBYOPT"] = "-r/untrusted/injection.rb"
    ENV["RUBYLIB"] = "/untrusted/lib"
    before = ENV.to_h.slice(*keys)
    Dir.mktmpdir do |dir|
      home = File.join(dir, "runtime")
      project = File.join(dir, "project")
      FileUtils.mkdir_p([File.join(home, "bin"), File.join(project, "bin")])
      launcher = File.join(home, "bin", "ace-nav")
      File.write(launcher, "#!/usr/bin/env ruby\nrequire 'json'\nputs JSON.generate(ENV.to_h.slice('ACE_TOOLCHAIN','GEM_HOME','GEM_PATH','RUBYOPT','RUBYLIB','BUNDLE_GEMFILE'))\n")
      File.chmod(0755, launcher)
      File.write(File.join(project, "bin", "ace-nav"), "#!/bin/sh\nexit 99\n")
      File.chmod(0755, File.join(project, "bin", "ace-nav"))
      verify = Ace::Lab::Organisms::Verify.new
      verify.instance_variable_set(:@runtime_gem_home, home)
      selected = verify.send(:nav_binary, project)
      assert_equal launcher, selected
      result = verify.send(:run_nav, [selected], project)
      assert_equal "ok", result["status"], result["err"]
      assert_equal({"ACE_TOOLCHAIN" => "installed", "GEM_HOME" => home, "GEM_PATH" => home}, JSON.parse(result["out"]))
      assert_equal before, ENV.to_h.slice(*keys)
      File.unlink(launcher)
      assert_raises(Ace::Support::Cli::Toolchain::Error) { verify.send(:nav_binary, project) }
    end
  ensure
    keys&.each { |key| ENV.delete(key) }
    previous&.each { |key, value| ENV[key] = value }
  end

  def test_auto_mode_nav_subprocess_inherits_project_environment
    require "rbconfig"
    previous = ENV.to_h.slice("ACE_TOOLCHAIN", "BUNDLE_GEMFILE", "RUBYOPT", "RUBYLIB")
    ENV["ACE_TOOLCHAIN"] = "auto"
    project_gemfile = File.expand_path("../../../Gemfile", __dir__)
    ENV["BUNDLE_GEMFILE"] = project_gemfile
    ENV["RUBYOPT"] = "-W0"
    ENV["RUBYLIB"] = "/project/lib"
    script = 'puts %w[ACE_TOOLCHAIN BUNDLE_GEMFILE RUBYOPT RUBYLIB].map { |key| "#{key}=#{ENV[key]}" }'
    result = Ace::Lab::Organisms::Verify.new.send(:run_nav, [RbConfig.ruby, "-e", script], Dir.pwd)
    assert_equal "ok", result["status"], result["err"]
    observed = result["out"].lines.map { |line| line.strip.split("=", 2) }.to_h
    assert_equal "auto", observed["ACE_TOOLCHAIN"]
    assert_equal project_gemfile, observed["BUNDLE_GEMFILE"]
    assert_includes observed.fetch("RUBYOPT").split, "-W0"
    assert_includes observed.fetch("RUBYLIB").split(File::PATH_SEPARATOR), "/project/lib"
  ensure
    %w[ACE_TOOLCHAIN BUNDLE_GEMFILE RUBYOPT RUBYLIB].each { |key| ENV.delete(key) }
    previous&.each { |key, value| ENV[key] = value }
  end

  def test_root_installer_never_executes_the_project_binstub
    argv_seen = []
    nav_runner = ->(argv, _cwd) { argv_seen << argv; {"status" => "ok", "out" => "resolved", "err" => ""} }
    verify = Ace::Lab::Organisms::Verify.new(nav_runner: nav_runner)

    Dir.mktmpdir do |dir|
      binstub = File.join(dir, "bin", "ace-nav")
      FileUtils.mkdir_p(File.join(dir, "bin"))
      FileUtils.touch(binstub)
      File.chmod(0o755, binstub)

      # Non-root keeps the executor's binary choice: the binstub.
      Process.stub :uid, 501 do
        assert_equal binstub, verify.send(:nav_binary, dir)
      end
      # Root never runs repository-controlled binstubs: PATH only.
      Process.stub :uid, 0 do
        assert_equal "ace-nav", verify.send(:nav_binary, dir)
      end
    end
  end

  def test_config_shape_failure_stays_fail_even_with_unset_path
      old = ENV["PATH"]
      ENV["PATH"] = ""
      begin
        adapters = organism.send(:check_adapters,
          {"adapters" => [{"id" => "hermes", "kind" => "communication",
                           "config" => "not-a-mapping", "command" => "git"}]})
        assert_equal "fail", adapters.first["status"], adapters.inspect
        assert_match(/configuration is not a mapping/, adapters.first["reason"])
      ensure
        ENV["PATH"] = old
      end
    end
end
