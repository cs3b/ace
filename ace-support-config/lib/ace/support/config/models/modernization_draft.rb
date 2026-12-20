# frozen_string_literal: true

require "fileutils"
require "yaml"

module Ace
  module Support
    module Config
      module Models
        class ModernizationDraft
          def self.create(root, gem, topic)
            unless /\Aace-[a-z0-9_-]+\z/.match?(gem) && /\A[a-z0-9_-]+\z/.match?(topic)
              raise Error, "Expected ace-GEM and a topic containing lowercase letters, digits, _ or -"
            end
            package = File.join(root, gem)
            package = root if File.file?(File.join(root, "#{gem}.gemspec"))
            raise Error, "No local #{gem}.gemspec" unless File.file?(File.join(package, "#{gem}.gemspec"))

            dir = File.join(package, "migrations")
            id = "#{gem}.#{topic}"
            Dir.glob(File.join(dir, "*.md")).each do |file|
              header = File.read(file)[/\A---\r?\n(.*?)^---\r?\n/m, 1]
              data = YAML.safe_load(header) if header
              raise Error, "#{id} already exists in #{file}" if data.is_a?(Hash) && data["id"] == id
            end

            # The encoder initializes its alphabet with to_set when loaded directly.
            require "set"
            require "ace/b36ts/atoms/compact_id_encoder"
            stamp = Ace::B36ts::Atoms::CompactIdEncoder.encode(Time.now.utc)
            path = File.join(dir, "#{stamp}-#{topic}.md")
            FileUtils.mkdir_p(dir)
            File.open(path, "wx") do |file|
              file.write(<<~MD)
                ---
                id: #{id}
                revision: 1
                introduced_in: "TODO"
                published_in: "TODO"
                title: TODO
                ---

                TODO: Describe the optional change and when it helps.
              MD
            end
            path
          rescue LoadError
            raise Error, "Include ace-b36ts in the authoring bundle to generate filenames."
          end
        end
      end
    end
  end
end
