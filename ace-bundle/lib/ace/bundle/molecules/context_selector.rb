# frozen_string_literal: true

require "json"

module Ace
  module Bundle
    module Molecules
      # Decide which sections to load before touching any section sources.
      class ContextSelector
        MODULE_KEYS = %w[description paths required links contracts views manifest runtime publication].freeze
        DEPENDENCIES = %w[dependencies devDependencies peerDependencies optionalDependencies].freeze
        GLOB_FLAGS = File::FNM_PATHNAME | File::FNM_DOTMATCH | File::FNM_EXTGLOB
        MANIFEST_LIMIT = 1024 * 1024

        def initialize(map, root:)
          @root = root
          mapping(map, "bundle.map", %w[required modules])
          @required = strings(map["required"], "bundle.map.required", required: true)
          modules = mapping(map["modules"], "bundle.map.modules")
          @modules = modules.to_h do |id, config|
            mapping(config, id, MODULE_KEYS)
            views = mapping(config.fetch("views", {}), "#{id}.views")
            manifest = relative(config["manifest"]) if config.key?("manifest")
            if manifest && File.basename(manifest) != "package.json"
              raise PresetLoadError, "#{id}.manifest must point to a package.json"
            end
            [id, {
              id: id, description: text(config["description"], "#{id}.description"),
              paths: strings(config["paths"], "#{id}.paths", required: true).map { |path| relative(path) },
              links: strings(config.fetch("links", []), "#{id}.links").map { |path| relative(path) },
              contracts: strings(config.fetch("contracts", []), "#{id}.contracts").map { |path| relative(path) },
              required: strings(config.fetch("required", []), "#{id}.required"),
              views: views.to_h { |view, sections| [view, strings(sections, "#{id}.views.#{view}")] },
              runtime: references(config.fetch("runtime", []), "#{id}.runtime", modules),
              publication: references(config.fetch("publication", []), "#{id}.publication", modules),
              manifest: manifest
            }]
          end
        end

        def validate_sections!(section_ids)
          references = @required + @modules.values.flat_map { |mod| mod[:required] + mod[:views].values.flatten }
          unknown = references - section_ids
          raise PresetLoadError, "Unknown required section #{unknown.uniq.join(', ')}" unless unknown.empty?
        end

        def select(modules: [], paths: [], view: nil)
          ids = references(modules, "modules", @modules)
          changes = strings(paths, "paths").map { |path| relative(path) }.uniq
          if !view.nil? && !@modules.values.any? { |mod| mod[:views].key?(view) }
            raise PresetLoadError, "Unknown view #{view.inspect}"
          end

          reasons = Hash.new { |hash, id| hash[id] = [] }
          ids.each { |id| reasons[id] << "explicit" }
          if view && ids.empty? && changes.empty?
            @modules.each { |id, mod| reasons[id] << "view: #{view}" if mod[:views].key?(view) }
          end

          contracts = []
          ownership = changes.map do |path|
            owners = @modules.keys.select { |id| matches?(@modules[id][:paths], path) }
            owners.each do |id|
              reasons[id] << "path: #{path}"
              contracts << id if matches?(@modules[id][:contracts], path)
            end
            status = %w[unowned owned][owners.size] || "ambiguous"
            {path: path, owners: owners, status: status}
          end
          add_consumers(reasons, contracts.uniq) unless contracts.empty?

          selected = reasons.slice(*@modules.keys).transform_values(&:uniq)
          sections = @required.dup
          selected.each_key do |id|
            sections.concat(@modules[id][:required])
            sections.concat(@modules[id][:views].fetch(view, []))
          end
          counts = sections.tally
          {
            sections: counts.keys, selected: selected, omitted: @modules.keys - selected.keys,
            paths: ownership, duplicates: counts.select { |_, count| count > 1 }.keys,
            unavailable_view: view ? selected.keys.reject { |id| @modules[id][:views].key?(view) } : [],
            navigation: @modules.values.map do |mod|
              mod.slice(:id, :description, :paths, :links, :contracts).merge(views: mod[:views].keys)
            end
          }
        end

        private

        # Only the original changed contracts can add consumers. Cycles do not expand further.
        def add_consumers(reasons, contracts)
          packages = @modules.transform_values { |mod| read_manifest(mod[:manifest]) if mod[:manifest] }
          contracts.each do |owner|
            package = packages[owner]&.fetch(:name)
            @modules.each do |id, mod|
              next if id == owner

              reasons[id] << "runtime: #{owner}" if mod[:runtime].include?(owner)
              reasons[id] << "publication: #{owner}" if mod[:publication].include?(owner)
              if package && packages[id]&.fetch(:dependencies)&.include?(package)
                reasons[id] << "dependency: #{package}"
              end
            end
          end
        end

        def read_manifest(path)
          root = File.realpath(@root)
          actual = File.realpath(path, root)
          unless actual.start_with?(File.join(root, "")) && File.basename(actual) == "package.json"
            raise PresetLoadError, "Manifest outside project or not a package.json: #{path}"
          end
          data = File.open(actual, File::RDONLY | File::NOFOLLOW | File::NONBLOCK) do |file|
            raise PresetLoadError, "Manifest must be a regular file: #{path}" unless file.stat.file?

            bytes = file.read(MANIFEST_LIMIT + 1).to_s
            raise PresetLoadError, "Manifest too large: #{path}" if bytes.bytesize > MANIFEST_LIMIT

            mapping(JSON.parse(bytes), path)
          end
          dependencies = DEPENDENCIES.flat_map do |field|
            entries = mapping(data.fetch(field, {}), "#{path} #{field}")
            entries.each { |name, version| text(version, "#{path} #{field}.#{name}") }
            entries.keys
          end
          {name: data.key?("name") ? text(data["name"], "#{path} name") : nil, dependencies: dependencies}
        rescue SystemCallError, JSON::ParserError => e
          raise PresetLoadError, "Cannot read manifest #{path} (#{e.class})"
        end

        def matches?(patterns, path)
          patterns.any? do |glob|
            # With FNM_PATHNAME, Ruby needs **/ followed by a filename pattern to recurse.
            glob = "#{glob}/*" if glob == "**" || glob.end_with?("/**")
            File.fnmatch?(glob, path, GLOB_FLAGS)
          end
        end

        def relative(value)
          path = text(value, "path").tr("\\", "/")
          parts = path.split("/").reject { |part| part.empty? || part == "." }
          if parts.empty? || path.match?(%r{\A(?:/|[A-Za-z][\w+.-]*:|~/)}) || parts.include?("..")
            raise PresetLoadError, "Expected a project-relative path, got #{value.inspect}"
          end
          parts.join("/")
        end

        def references(ids, label, modules)
          unknown = strings(ids, label) - modules.keys
          raise PresetLoadError, "Unknown module in #{label}: #{unknown.join(", ")}" unless unknown.empty?

          ids
        end

        def mapping(value, label, keys = nil)
          raise PresetLoadError, "#{label} must be a mapping" unless value.is_a?(Hash)

          value.each_key do |key|
            text(key, "#{label} key")
            raise PresetLoadError, "Unknown key #{label}.#{key}" if keys && !keys.include?(key)
          end
          value
        end

        def strings(value, label, required: false)
          unless value.is_a?(Array) && (!required || !value.empty?)
            raise PresetLoadError, "#{label} must be #{required ? "a nonempty" : "an"} array of strings"
          end
          value.each { |entry| text(entry, label) }
        end

        def text(value, label)
          unless value.is_a?(String) && !value.strip.empty? && !value.include?("\0")
            raise PresetLoadError, "#{label} must be a nonempty string"
          end
          value
        end
      end
    end
  end
end
