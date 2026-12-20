# frozen_string_literal: true

require "json"
require_relative "../models/modernization_catalog"
require_relative "../models/modernization_state"

module Ace
  module Support
    module Config
      module Organisms
        class Modernize
          HELP = <<~TEXT
            Usage: ace-config modernize [COMMAND]
              new GEM TOPIC           Draft a timestamped tip in a local gem
              list [--json]           New suggestions in this bundle (default)
              show ID                 Read one document
              mark ID --revision N    Remember a reviewed revision, with or without edits
              finish                  Record versions for gems with nothing left to read
              status [--json]         Installed and last reviewed versions
              skill                   Read the packaged as-ace-modernize skill
              run TARGET              Start the skill using an interactive ace-llm target
          TEXT

          def run(argv)
            json = argv.last == "--json" && argv.pop
            command = argv.shift || "list"
            return puts HELP if %w[help --help -h].include?(command) || argv.include?("--help")

            raise Error, HELP if json && !%w[list status].include?(command)

            finder = Fs::Molecules::ProjectRootFinder
            root = finder.find(markers: %w[Gemfile .git]) || finder.find_or_current(markers: %w[.ace])
            if command == "new"
              raise Error, HELP unless argv.size == 2

              require_relative "../models/modernization_draft"
              return puts Models::ModernizationDraft.create(root, *argv)
            end
            catalog = Models::ModernizationCatalog.new
            state = Models::ModernizationState.new(catalog, root)

            case [command, *argv]
            in ["list"]
              rows = state.pending.map { |doc| doc.except(:path) }
              return puts JSON.generate(rows) if json
              return puts "No new ACE suggestions." if rows.empty?

              rows.each { |doc| puts "#{doc[:id]} r#{doc[:revision]}  #{doc[:title]}" }
            in ["status"]
              rows = state.status
              return puts JSON.generate(rows) if json

              puts "Gem  Installed  Previous  Modernized"
              rows.each { |row| puts row.values.map { |v| v || "-" }.join("  ") }
            in ["show", id]
              puts File.read(catalog.fetch(id).fetch(:path))
            in ["mark", id, "--revision", revision]
              changed = state.mark(id, Integer(revision, 10))
              puts "#{changed ? "Reviewed" : "Already reviewed"} #{id} r#{revision}"
            in ["finish"]
              puts state.finish ? "Updated reviewed versions." : "No version changes."
            in ["skill"]
              puts catalog.skill
            in ["run", target]
              raise Error, "Specify an interactive ace-llm target." if target.start_with?("-")
              raise Error, "Install ace-llm in this bundle to start an interactive target." unless catalog.packages.key?("ace-llm")

              prompt = "Follow this ACE skill in the current project:\n\n#{catalog.skill}"
              exec(Gem.ruby, Gem.bin_path("ace-llm", "ace-llm"), target, prompt, "--interactive")
            else
              raise Error, HELP
            end
          rescue Error, ArgumentError, SystemCallError, Psych::Exception, Gem::Exception => e
            warn e.message
            exit 1
          end
        end
      end
    end
  end
end
