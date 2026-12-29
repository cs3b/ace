# frozen_string_literal: true

require "digest"
require "json"
require_relative "git_changes"
require_relative "ruby_impact"

module Ace
  module TestRunner
    module Molecules
      # Computes input compatibility without running test or gemspec code.
      class RubyInputSnapshot
        REQUEST_KEYS = %w[target module filter seed config_path direct subprocess per_file run_in_single_batch].freeze
        SHARED = RubyImpact::SHARED_INPUT

        def self.slot(package, target, occurrence = 1)
          token = JSON.generate([target, package.slice("name", "path", "selectors")])
          Digest::SHA256.hexdigest(JSON.generate([token, occurrence]))
        end

        def initialize(root, packages)
          @root = File.realpath(root)
          @packages = packages
        end

        def fingerprint(package, options, environment)
          return if package["javascript"]

          paths = GitChanges.current_paths(@root)
          current = package.fetch("path")
          return unless current == @root || current.start_with?(@root + File::SEPARATOR)

          owners = dependency_paths(current)
          files = paths.select do |file|
            SHARED.match?(file) || owners.any? { |directory| File.join(@root, file).start_with?(directory + File::SEPARATOR) }
          end
          files.concat(owners.filter_map do |directory|
            relative = directory.delete_prefix(@root + File::SEPARATOR)
            settings = (directory == @root) ? ".bundle/config" : File.join(relative, ".bundle/config")
            settings if File.file?(File.join(@root, settings))
          end)
          files << options["config_path"] if options["config_path"]
          options = options.slice(*REQUEST_KEYS).sort
          data = files.uniq.sort.map { |file| file_digest(file) }
          Digest::SHA256.hexdigest(JSON.generate([
            @root, package.slice("name", "path", "selectors", "seed"), options, toolchain,
            environment.channel_payload, data
          ]))
        rescue Error, SystemCallError
          nil
        end

        private

        def dependency_paths(path)
          packages = (@packages.map { |item| item.fetch("path") } + [path]).uniq
          by_gem = {}
          specs = packages.to_h do |directory|
            names = Dir.glob(File.join(directory, "*.gemspec"))
            names.each do |name|
              gem = File.basename(name, ".gemspec")
              if by_gem.key?(gem) && by_gem.fetch(gem) != directory
                raise Error, "Unclear runtime owner for #{gem}"
              end
              by_gem[gem] = directory
            end
            [directory, names]
          end
          checked = {}
          remaining = [path]
          until remaining.empty?
            root = remaining.shift
            next if checked[root]

            checked[root] = true
            specs.fetch(root).each do |path_to_spec|
              RubyImpact.dependencies(File.read(path_to_spec), path_to_spec).each do |dependency|
                remaining << by_gem[dependency] if by_gem.key?(dependency)
              end
            end
          end
          checked.keys
        end

        def file_digest(file)
          path = File.expand_path(file, @root)
          return [file, "missing"] unless File.exist?(path)

          unless File.file?(path) && File.realpath(path).start_with?(@root + File::SEPARATOR)
            raise Error, "Cannot verify executable input #{file}"
          end
          [file, Digest::SHA256.file(path).hexdigest]
        end

        def toolchain
          @toolchain ||= begin
            runner = Gem.loaded_specs.fetch("ace-test-runner").full_gem_path
            implementation = Dir.glob(File.join(runner, "{exe,lib}/**/*")).select { |file| File.file?(file) }
            [
              RUBY_DESCRIPTION, RbConfig.ruby, Ace::Support::Cli::Toolchain.installed?,
              Gem.loaded_specs.values.map { |spec| [spec.name, spec.version.to_s, spec.full_gem_path] }.sort,
              implementation.map { |file| [file.delete_prefix(runner), Digest::SHA256.file(file).hexdigest] }
            ]
          end
        end
      end
    end
  end
end
