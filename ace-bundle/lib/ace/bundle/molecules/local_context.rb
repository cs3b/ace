# frozen_string_literal: true

require "yaml"

module Ace
  module Bundle
    module Molecules
      # Shared by the map loader and the read-only migration inventory.
      module LocalContext
        private

        def parse_document(yaml, path)
          # A duplicate YAML key would silently discard a required section.
          raise PresetLoadError, "Invalid UTF-8 in #{path}" unless yaml.valid_encoding?
          tree = Psych.parse_stream(yaml)
          raise PresetLoadError, "Expected one document in #{path}" unless tree.children.one?
          tree.each do |node|
            next unless node.mapping?

            keys = node.children.each_slice(2).map { |key, _| key.value if key.scalar? }
            raise PresetLoadError, "YAML merge keys are not supported in #{path}" if keys.include?("<<")
            raise PresetLoadError, "Duplicate or invalid key in #{path}" if keys.include?(nil) || keys.uniq != keys
          end
          YAML.safe_load(yaml)
        rescue Psych::Exception => e
          raise PresetLoadError, "Invalid YAML in #{path} (#{e.class})"
        end

        def local_file(path)
          if path.start_with?("/", "~") || path.include?("\\") || path.split("/").include?("..") ||
              path.match?(/\A[A-Za-z][\w+.-]*:/)
            raise PresetLoadError, "Expected a project-relative file: #{path}"
          end
          real = File.realpath(path, @root)
          unless real.start_with?(File.join(@root, "")) && File.file?(real) && File.readable?(real)
            raise PresetLoadError, "Not a readable file inside the project: #{path}"
          end
          real
        rescue SystemCallError => e
          raise PresetLoadError, "Cannot access required file #{path} (#{e.class})"
        end

        # Navigation is advisory. Check metadata only, never open a linked body.
        def available_link?(path)
          local_file(path)
          true
        rescue PresetLoadError
          false
        end
      end
    end
  end
end
