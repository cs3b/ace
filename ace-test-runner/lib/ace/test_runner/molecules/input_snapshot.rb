# frozen_string_literal: true

require "digest"
require "json"
require_relative "git_changes"
require_relative "package_impact"

module Ace
  module TestRunner
    module Molecules
      # Computes input compatibility without invoking a test engine or project code.
      class InputSnapshot
        REQUEST_KEYS = %w[target module filter seed config_path direct subprocess per_file run_in_single_batch].freeze
        SHARED = PackageImpact::SHARED_INPUT
        GROUP_KEYS = %w[name path selectors native_cases javascript].freeze

        def self.slot(package, target, occurrence = 1)
          token = JSON.generate([target, package.slice(*GROUP_KEYS)])
          Digest::SHA256.hexdigest(JSON.generate([token, occurrence]))
        end

        def initialize(root, packages)
          @root = File.realpath(root)
          @packages = packages
        end

        def fingerprint(package, options, environment)
          paths = GitChanges.current_paths(@root)
          current = package.fetch("path")
          return unless current == @root || current.start_with?(@root + File::SEPARATOR)

          owners = dependencies_for(package)
          files = paths.select do |file|
            SHARED.match?(file) || owners.any? do |owner|
              File.join(@root, file).start_with?(owner.fetch("path") + File::SEPARATOR) ||
                PackageInputs.consumes?(owner, file)
            end
          end
          files.concat(owners.flat_map do |owner|
            directory = owner.fetch("path")
            relative = directory.delete_prefix(@root + File::SEPARATOR)
            settings = (directory == @root) ? ".bundle/config" : File.join(relative, ".bundle/config")
            private_files = Dir.glob(File.join(directory, ".env*")).select { |file| File.file?(file) }
            private_files << settings if File.file?(File.join(@root, settings))
            private_files
          end)
          files.concat(Dir.glob(File.join(@root, ".env*")).select { |file| File.file?(file) })
          config_path = options["config_path"]
          files << config_path if config_path
          request = options.slice(*REQUEST_KEYS).sort
          links = GitChanges.gitlinks(@root)
          files = files.uniq.sort
          data = files.map do |file|
            links[file] ? gitlink_digest(file, links.fetch(file)) : file_digest(file, paths, files)
          end
          clean_state = GitChanges.clean?(@root) if clean_reuse_policy?(package)
          node_packages = owners.select { |owner| owner["javascript"] }
          node_toolchain = node_inputs(node_packages, environment, config_path) if node_packages.any?
          Digest::SHA256.hexdigest(JSON.generate([
            @root, package.slice(*GROUP_KEYS, "seed"), request, toolchain, node_toolchain, environment.channel_payload, data, clean_state
          ]))
        rescue Error, SystemCallError
          nil
        end

        def reusable?(package)
          !clean_reuse_policy?(package) || GitChanges.clean?(@root)
        end

        private

        def clean_reuse_policy?(package)
          @packages.find { |entry| entry["path"] == package["path"] }&.dig("policy", :clean_reuse) == true
        end

        def gitlink_digest(file, indexed)
          path = File.expand_path(file, @root)
          git_file = File.join(path, ".git")
          unless path.start_with?(@root + File::SEPARATOR) && File.realpath(path) == path && File.exist?(git_file)
            raise Error, "Cannot verify uninitialized submodule #{file}"
          end
          stdout, _error, status = Open3.capture3(GitChanges::GIT_ENV, "git", "-C", path, "rev-parse", "--verify", "HEAD")
          raise Error, "Cannot verify dirty or unavailable submodule #{file}" unless status.success? && GitChanges.clean?(path)

          [file, "gitlink", indexed, stdout.strip]
        end

        def dependencies_for(package)
          inventory = @packages.to_h { |item| [item.fetch("name"), item] }
          name = package.fetch("name")
          inventory[name] = package.merge(inventory.fetch(name, {}))
          by_gem = inventory.keys.to_h { |name| [name, name] }
          specs = inventory.to_h do |name, item|
            files = Dir.glob(File.join(item.fetch("path"), "*.gemspec"))
            files.each do |file|
              gem = File.basename(file, ".gemspec")
              if by_gem.key?(gem) && by_gem.fetch(gem) != name
                raise Error, "Unclear runtime owner for #{gem}"
              end
              by_gem[gem] = name
            end
            [name, files]
          end
          checked = {}
          remaining = [package.fetch("name")]
          until remaining.empty?
            name = remaining.shift
            next if checked[name]

            item = inventory.fetch(name)
            checked[name] = item
            specs.fetch(name).each do |path_to_spec|
              PackageImpact.dependencies(File.read(path_to_spec), path_to_spec).each do |dependency|
                remaining << by_gem[dependency] if by_gem.key?(dependency)
              end
            end
            manifest = File.join(item.fetch("path"), "package.json")
            source = File.read(manifest) if item["javascript"] && File.file?(manifest)
            remaining.concat(PackageInputs.dependencies(item, inventory, manifest: source))
          end
          checked.values
        end

        def node_inputs(packages, environment, config_path)
          executables = packages.map do |package|
            config = ConfigLoader.new.load_for_package(@root, package.fetch("path"), config_path)
            policy = environment.merge_with(Models::EnvironmentPolicy.from_config(config[:environment]))
            path = policy.overrides.fetch("PATH", ENV.fetch("PATH", ""))
            node = path.split(File::PATH_SEPARATOR).map { |directory| File.join(directory, "node") }
              .find { |file| File.file?(file) && File.executable?(file) }
            raise Error, "Cannot verify the Node executable" unless node

            node = File.realpath(node)
            [package.fetch("name"), node, file_stat(File.stat(node)), policy.channel_payload]
          end
          installs = packages.flat_map do |package|
            Pathname.new(package.fetch("path")).ascend.take_while do |directory|
              directory.to_s == @root || directory.to_s.start_with?(@root + File::SEPARATOR)
            end.map { |directory| directory.join("node_modules").to_s }
          end.uniq.select { |install| File.directory?(install) }
          [executables, installs.sort.map { |install| installation_signature(install) }]
        end

        def installation_signature(install)
          raise Error, "Node installation is outside the checkout" unless File.realpath(install) == install

          digest = Digest::SHA256.new
          Dir.glob("**/*", File::FNM_DOTMATCH, base: install).each do |relative|
            next if relative == "." || relative.split("/").any? { |part| %w[.cache .vite .vite-temp].include?(part) }

            file = File.join(install, relative)
            stat = File.lstat(file)
            target = nil
            if stat.symlink?
              resolved = File.realpath(file) rescue nil
              if resolved && !resolved.start_with?(@root + File::SEPARATOR)
                raise Error, "Node dependency link is outside the checkout"
              end
              target = [File.readlink(file), resolved]
            end
            digest.update(JSON.generate([relative, file_stat(stat), target]))
          end
          [install, digest.hexdigest]
        end

        def file_stat(stat)
          [stat.ino, stat.dev, stat.mode, stat.size, stat.ctime.to_i, stat.ctime.nsec, stat.mtime.to_i, stat.mtime.nsec]
        end

        def file_digest(file, paths, files)
          path = File.expand_path(file, @root)
          return symlink_digest(file, path, paths, files) if File.symlink?(path)
          return [file, "missing"] unless File.exist?(path)

          unless File.file?(path) && File.realpath(path).start_with?(@root + File::SEPARATOR)
            raise Error, "Cannot verify executable input #{file}"
          end
          [file, Digest::SHA256.file(path).hexdigest]
        end

        def symlink_digest(file, path, paths, files)
          link = File.readlink(path)
          prefix = @root + File::SEPARATOR
          begin
            target = File.realpath(path)
          rescue Errno::ENOENT
            raise unless File.absolute_path(link, File.dirname(path)).start_with?(prefix)

            return [file, "dangling", link]
          end
          raise Error, "Link outside checkout: #{file}" unless target.start_with?(prefix)

          relative = target.delete_prefix(prefix)
          if File.file?(target)
            return [file, "symlink", link, relative, Digest::SHA256.file(target).hexdigest]
          end

          # Git lists the link and its destination separately. Only accept a
          # directory when this fingerprint already covers its source entries.
          directory = relative + File::SEPARATOR
          members = paths.select { |entry| entry.start_with?(directory) }
          unless File.directory?(target) && !path.start_with?(target + File::SEPARATOR) &&
              members.any? && (members - files).empty?
            raise Error, "Unverified directory link: #{file}"
          end
          [file, "directory-link", link, relative]
        end

        def toolchain
          @toolchain ||= begin
            # Source checkouts can load via require_relative without activating
            # this gem. Fingerprint the actual implementation in either mode.
            runner = File.realpath("../../../..", __dir__)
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
