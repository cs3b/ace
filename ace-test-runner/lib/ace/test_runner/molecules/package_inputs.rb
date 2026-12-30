# frozen_string_literal: true

require "json"

module Ace
  module TestRunner
    module Molecules
      # Project-owned connections between packages, including shared files
      # that are outside any package directory.
      module PackageInputs
        module_function

        def inputs(package)
          list = package.fetch("inputs", [])
          unless list.is_a?(Array) && list.all? { |path| path.is_a?(String) && !path.empty? &&
              !path.start_with?("/") && !path.split("/").include?("..") }
            raise Error, "inputs for #{package.fetch('name')} must be repository-relative path patterns"
          end
          list
        end

        def consumes?(package, path)
          inputs(package).any? { |pattern| File.fnmatch?(pattern, path, File::FNM_PATHNAME | File::FNM_EXTGLOB) }
        end

        def dependencies(package, inventory, manifest: nil)
          declared = package.fetch("depends_on", [])
          unless declared.is_a?(Array) && declared.all? { |name| name.is_a?(String) && inventory.key?(name) }
            raise Error, "Package #{package.fetch('name')} declares an unknown dependency"
          end

          (declared + npm_dependencies(manifest).select { |name| inventory.key?(name) }).uniq - [package.fetch("name")]
        end

        def npm_dependencies(source)
          return [] unless source

          data = JSON.parse(source)
          raise Error, "Cannot verify npm dependency mapping" unless data.is_a?(Hash)

          %w[dependencies devDependencies peerDependencies optionalDependencies].flat_map do |section|
            mapping = data[section]
            next [] if mapping.nil?

            raise Error, "Invalid npm dependency mapping in #{section}" unless mapping.is_a?(Hash)

            mapping.keys
          end.uniq
        rescue JSON::ParserError, NoMethodError
          raise Error, "Cannot verify npm dependency mapping"
        end
      end
    end
  end
end
