# frozen_string_literal: true

require "test_helper"
require "ace/support/config/cli"
require "ace/support/config/organisms/modernize"

module Ace
  module Support
    module Config
      class ModernizeTest < TestCase
        Spec = Struct.new(:name, :version, :full_gem_path)
        STATE = ".ace/config/modernization.yml"

        def test_discovery_only_returns_headers_and_does_not_write
          project do
            assert_equal "ace-example.map r1  Context map\n", cli
            assert_equal [{"id" => "ace-example.map", "revision" => 1, "gem" => "ace-example",
                           "title" => "Context map", "published_in" => "0.5.0", "introduced_in" => "0.3.0"}],
              JSON.parse(cli("list", "--json"))
            assert_includes cli("show", "ace-example.map"), "Keep your default."
            assert_equal %w[ace-example ace-handbook], status.keys
            refute_path_exists STATE
          end
        end

        def test_mark_from_a_subdirectory_persists_only_review_and_repeated_runs_do_not_write
          project do
            FileUtils.mkdir_p("src/.ace")
            Dir.chdir("src") { assert_includes mark, "Reviewed" }
            refute_path_exists File.join("src", STATE)
            cli("finish")
            row = YAML.safe_load_file(STATE).fetch("packages").fetch("ace-example")
            assert_equal({"previous" => nil, "modernized" => "0.5.0", "reviewed" => {"ace-example.map" => 1}}, row)
            stat = File.stat(STATE)
            assert_includes mark, "Already reviewed"
            assert_equal "No new ACE suggestions.\n", cli
            assert_equal "No version changes.\n", cli("finish")
            assert_equal stat.ino, File.stat(STATE).ino
            assert_equal stat.mtime, File.mtime(STATE)
          end
        end

        def test_independent_versions_and_revisions
          project do |spec|
            mark
            spec.version = Gem::Version.new("0.6.0")
            assert_equal "0.5.0", status["ace-example"]["modernized"]
            assert_empty JSON.parse(cli("--json"))
            cli("finish")
            assert_equal "0.5.0", status["ace-example"]["previous"]
            assert_equal "0.6.0", status["ace-example"]["modernized"]

            spec.version = Gem::Version.new("0.7.0")
            tip("map", 2)
            tip("other")
            cli("finish")
            assert_equal "0.6.0", status["ace-example"]["modernized"]
            assert_equal 2, JSON.parse(cli("--json")).size
            assert_includes failure("mark", "ace-example.map", "--revision", "1"), "Revision changed"
            mark("map", 2)
            assert_equal "0.6.0", status["ace-example"]["modernized"]
            mark("other")
            assert_equal "0.7.0", status["ace-example"]["modernized"]
            assert_equal "0.6.0", status["ace-example"]["previous"]
            tip("map", 1)
            assert_empty JSON.parse(cli("--json"))
          end
        end

        def test_finish_leaves_unread_tips_and_records_a_gem_without_tips
          project do
            assert_includes cli("finish"), "Updated"
            assert_nil status["ace-example"]["modernized"]
            assert_equal "0.5.0", status["ace-handbook"]["modernized"]
            assert_includes cli, "ace-example.map"
          end
        end

        def test_bad_advice_warns_without_hiding_other_topics_or_claiming_completion
          project do
            File.write("ace-example/migrations/empty.md", "---\nid: bad\n---\n")
            FileUtils.cp("ace-example/migrations/map.md", "ace-example/migrations/duplicate.md")
            output, warnings = capture_io { CLI.start(%w[modernize list]) }
            assert_includes warnings, "duplicate ID"
            assert_includes warnings, "empty.md"
            assert_includes warnings, "map.md"
            assert_includes output, "No new"
            capture_io do
              assert_includes failure("mark", "ace-example.map", "--revision", "1"), "Unknown"
              cli("finish")
              assert_nil status["ace-example"]["modernized"]
            end
          end
        end

        def test_unknown_id_and_invalid_state_do_not_overwrite_data
          project do
            assert_includes failure("show", "../secret"), "Unknown suggestion"
            assert_includes failure("mark", "ace-example.map"), "Usage"
            refute_path_exists STATE
            FileUtils.mkdir_p(File.dirname(STATE))
            File.write(STATE, "old: state")
            assert_includes failure("finish"), "Invalid modernization state"
            assert_equal "old: state", File.read(STATE)
          end
        end

        def test_run_passes_the_packaged_skill_to_the_selected_interactive_target
          project do
            assert_equal "Agent instructions\n", cli("skill")
            assert_includes failure("run", "codex"), "Install ace-llm"
            Models::ModernizationCatalog.specs << Spec.new("ace-llm", Gem::Version.new("0.4.0"), File.expand_path("llm"))
            runner = Organisms::Modernize.new
            Gem.stub(:bin_path, "/bin/ace-llm") do
              runner.stub(:exec, ->(*args) { args }) do
                args = runner.run(%w[run codex])
                assert_equal [Gem.ruby, "/bin/ace-llm", "codex"], args.take(3)
                assert_includes args[3], "Agent instructions"
                assert_equal "--interactive", args.last
              end
            end
            FileUtils.rm("ace-handbook/handbook/skills/as-ace-modernize/SKILL.md")
            assert_includes failure("skill"), "update ace-handbook"
          end
        end

        def test_order_mixed_gems_partial_review_and_rename
          project do
            tip("module-context")
            dated("b", "8zi001")
            dated("a", "8zi001", ["ace-handbook.last"])
            dated("last", "8zi002", [], "ace-handbook")
            assert_equal %w[ace-example.map ace-example.module-context ace-example.b ace-handbook.last ace-example.a], ids
            mark
            File.rename("ace-example/migrations/map.md", "ace-example/migrations/8zi003-map.md")
            cli("mark", "ace-handbook.last", "--revision", "1")
            assert_equal %w[ace-example.module-context ace-example.a ace-example.b], ids
            rows = JSON.parse(cli("--json"))
            refute rows.first.key?("b36ts")
            assert_equal "8zi001", rows[1]["b36ts"]
            assert_equal ["ace-handbook.last"], rows[1]["after"]
          end
        end

        def test_cycle_preserves_downstream_order_and_missing_refs_are_advisory
          project do
            dated("first", "8zi001", ["ace-example.z"])
            dated("z", "8zi002", ["ace-example.y"])
            dated("y", "8zi003", ["ace-example.z", "ace-other.x"])
            out, err = capture_io { CLI.start(%w[modernize list --json]) }
            assert_includes err, "cycle"
            assert_includes err, "missing predecessor ace-other.x"
            assert_equal %w[ace-example.map ace-example.z ace-example.y ace-example.first],
              JSON.parse(out).map { |row| row["id"] }
          end
        end

        def test_authoring_never_overwrites_or_writes_outside_a_local_gem
          project do
            File.write("ace-example/ace-example.gemspec", "")
            assert_includes failure("new", "ace-example", "../bad"), "Expected"
            assert_includes failure("new", "ace-example", "map"), "already exists"
            assert_includes failure("new", "ace-missing", "one"), "No local"
            path = cli("new", "ace-example", "sample").strip
            assert_match %r{/migrations/[a-z0-9]{6}-sample.md$}, path
            assert_includes File.read(path), "id: ace-example.sample"
            assert_includes failure("new", "ace-example", "sample"), "already exists"
            refute_path_exists STATE
          end
        end

        private

        def ids
          JSON.parse(cli("--json")).map { |row| row.fetch("id") }
        end

        def dated(topic, stamp, after = [], gem = "ace-example")
          FileUtils.mkdir_p("#{gem}/migrations")
          text = File.read("ace-example/migrations/map.md").sub("ace-example.map", "#{gem}.#{topic}")
          File.write("#{gem}/migrations/#{stamp}-#{topic}.md", text.sub("revision:", "after: #{after.to_json}\nrevision:"))
        end


        def project
          with_temp_config("Gemfile" => "", "src" => {}, "ace-example/migrations" => {},
            "ace-handbook/handbook/skills/as-ace-modernize/SKILL.md" => "Agent instructions") do
            specs = %w[ace-example ace-handbook unrelated].map do |name|
              Spec.new(name, Gem::Version.new("0.5.0"), File.expand_path(name))
            end
            tip("map")
            Models::ModernizationCatalog.stub(:specs, specs) { yield specs.first }
          end
        end

        def tip(name, revision = 1)
          File.write("ace-example/migrations/#{name}.md", <<~MD)
            ---
            id: ace-example.#{name}
            revision: #{revision}
            introduced_in: "0.3.0"
            published_in: "0.5.0"
            title: Context map
            ---
            Keep your default.
          MD
        end

        def cli(*args)
          capture_io { CLI.start(["modernize", *args]) }.first
        end

        def mark(name = "map", revision = 1)
          cli("mark", "ace-example.#{name}", "--revision", revision.to_s)
        end

        def status
          JSON.parse(cli("status", "--json")).to_h { |row| [row["gem"], row] }
        end

        def failure(*args)
          capture_io do
            error = assert_raises(SystemExit) { CLI.start(["modernize", *args]) }
            assert_equal 1, error.status
          end.last
        end
      end
    end
  end
end
