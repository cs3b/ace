# frozen_string_literal: true

require "test_helper"
require "ace/support/config/cli"
require "ace/support/config/organisms/modernize"

module Ace
  module Support
    module Config
      class PortableModernizationTest < TestCase
        ROOT = File.expand_path("../../..", __dir__)
        TIPS = %w[ace-handbook.baseline ace-docs.tools-index ace-bundle.module-context ace-task.task-planning ace-assign.selective-context]
        STATE = ".ace/config/modernization.yml"

        def test_clean_project_reviews_packaged_tips_without_activating_a_map
          in_project do
            rows = suggestions
            assert_equal TIPS, rows.map { |row| row.fetch("id") } & TIPS
            review(rows)
            assert_empty suggestions
            refute_path_exists ".ace/bundle/context.yml"
            assert_includes cli("skill"), "deferred"
          end
        end

        def test_previous_reviews_resurface_once_and_local_choices_survive
          in_project do
            packages = {}
            suggestions.each do |row|
              id = row.fetch("id")
              next if id == "ace-assign.selective-context"

              entry = packages[row.fetch("gem")] ||= {"modernized" => "0.1.0", "reviewed" => {}}
              entry["reviewed"][id] = {"ace-handbook.baseline" => 1, "ace-docs.tools-index" => 1, "ace-bundle.module-context" => 2,
                "ace-task.task-planning" => 1}.fetch(id, row.fetch("revision"))
            end
            FileUtils.mkdir_p(".ace/config")
            File.write(STATE, YAML.dump({"schema_version" => 1, "packages" => packages}))
            local = ".agents/skills/as-onboard/SKILL.md"
            FileUtils.mkdir_p(File.dirname(local))
            File.write(local, "Keep project-base")
            stale = ".agents/skills/as-ace-modernize/SKILL.md"
            FileUtils.mkdir_p(File.dirname(stale))
            File.write(stale, "Check only unread tips")
            rows = suggestions
            assert_equal TIPS, rows.map { |row| row.fetch("id") }
            review(rows)
            snapshot = File.read(STATE)
            assert_equal "0.1.0", YAML.safe_load(snapshot).dig("packages", "ace-task", "previous")
            assert_empty suggestions
            assert_includes cli("show", "ace-handbook.baseline"), "ace-config modernize skill"
            installed = cli("skill")
            assert_includes installed, "even when the list is empty"
            assert_includes installed, "deferred"
            assert_equal "Check only unread tips", File.read(stale)
            cli("finish")
            assert_equal snapshot, File.read(STATE)
            assert_equal "Keep project-base", File.read(local)
            refute_path_exists ".ace/bundle/context.yml"
          end
        end

        private

        def in_project(&block)
          specs = %w[ace-assign ace-task ace-bundle ace-docs ace-handbook].map do |name|
            dir = File.join(ROOT, name)
            skip "Requires the ACE monorepo" unless File.directory?(dir)
            spec = Dir.chdir(dir) { Gem::Specification.load(File.join(dir, "#{name}.gemspec")) }
            Dir.glob("migrations/*.md", base: dir).each { |file| assert_includes spec.files, file }
            spec.full_gem_path = dir
            spec
          end
          with_temp_config("Gemfile" => "") do
            Models::ModernizationCatalog.stub(:specs, specs, &block)
          end
        end

        def suggestions
          JSON.parse(cli("list", "--json"))
        end

        def review(rows)
          rows.each do |row|
            id = row.fetch("id")
            assert_includes cli("show", id), "id: #{id}"
            cli("mark", id, "--revision", row.fetch("revision").to_s)
          end
          cli("finish")
        end

        def cli(*args)
          capture_io { CLI.start(["modernize", *args]) }.first
        end
      end
    end
  end
end
