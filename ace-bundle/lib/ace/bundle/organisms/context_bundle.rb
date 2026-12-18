# frozen_string_literal: true

require "yaml"
require "json"
require_relative "../molecules/context_selector"
require_relative "../atoms/section_validator"

module Ace
  module Bundle
    module Organisms
      # An opt-in local section catalog. Plan first, then open the selected sources.
      # Never compose presets, interpolate templates or resolve protocols during discovery.
      class ContextBundle
        MAP = ".ace/bundle/context.yml"
        SOURCES = %w[files commands].freeze

        def initialize(root:, max_size: nil, timeout: nil, allow_commands: false)
          @root = File.realpath(root)
          @limit = max_size || Ace::Core::Atoms::FileReader::MAX_FILE_SIZE
          @timeout = timeout
          @allow_commands = allow_commands
        end

        def configured?
          return false if File.identical?(@root, Dir.home)

          File.lstat(File.join(@root, MAP))
          true
        rescue Errno::ENOENT
          false
        end

        def load(modules: [], paths: [], view: nil, preview: false, format: "markdown")
          raise PresetLoadError, "Use markdown or json for context maps" unless %w[markdown json].include?(format)
          config = read_config
          selector = Molecules::ContextSelector.new(config["map"], root: @root)
          selector.validate_sections!(config.fetch("sections").keys)
          plan = selector.select(modules: modules, paths: paths, view: view)
          plan[:view] = view if view
          plan[:navigation].each do |mod|
            mod[:unavailable_links] = mod[:links].reject { |path| available_link?(path) }
          end
          sources = collect(plan, config.fetch("sections"))
          expand(plan, sources) unless preview
          plan[:source_bytes] = plan[:files].sum { |file| file[:bytes] }
          plan[:command_bytes] = plan[:commands].sum { |cmd| cmd[:bytes] } unless preview
          content = format == "json" ? JSON.pretty_generate(plan) : markdown(plan, preview)
          Models::BundleData.new(
            preset_name: "onboard", files: plan[:files], commands: plan[:commands], content: content,
            metadata: {rendered_format: format, output: "stdio", context: plan, bytes: content.bytesize}
          )
        rescue SystemCallError, ArgumentError => e
          raise PresetLoadError, "Cannot load #{MAP}: #{e.message}"
        end

        private

        def read_config
          path = local_file(MAP)
          # A duplicate YAML key would silently discard a required section.
          yaml = File.read(path, encoding: "UTF-8")
          raise PresetLoadError, "Invalid UTF-8 in #{MAP}" unless yaml.valid_encoding?
          tree = Psych.parse_stream(yaml)
          raise PresetLoadError, "Expected one document in #{MAP}" unless tree.children.one?
          tree.each do |node|
            next unless node.mapping?

            keys = node.children.each_slice(2).map { |key, _| key.value if key.scalar? }
            raise PresetLoadError, "YAML merge keys are not supported in #{MAP}" if keys.include?("<<")
            raise PresetLoadError, "Duplicate or invalid key in #{MAP}" if keys.include?(nil) || keys.uniq != keys
          end
          document = YAML.safe_load(yaml)
          config = document["bundle"] if document.is_a?(Hash) && document.keys == ["bundle"]
          unless config.is_a?(Hash) && config.keys.sort_by(&:to_s) == %w[map sections] && config["sections"].is_a?(Hash)
            raise PresetLoadError, "#{MAP} requires bundle.map and bundle.sections"
          end
          validate_sections(config["sections"])
          config
        rescue Psych::Exception => e
          raise PresetLoadError, "Invalid YAML in #{MAP} (#{e.class})"
        end

        # The trusted map uses the file and command subset of bundle sections.
        # Reject unsupported inputs rather than silently dropping a requirement.
        def validate_sections(sections)
          sections.each do |name, section|
            unless name.is_a?(String) && section.is_a?(Hash) && (section.keys - SOURCES - ["title"]).empty?
              raise PresetLoadError, "Invalid mapped section #{name.inspect}. Use title, files and commands."
            end
            lists = SOURCES.map { |key| section.fetch(key, []) }
            unless lists.all? { |list| list.is_a?(Array) && list.all? { |v| v.is_a?(String) && !v.strip.empty? && !v.include?("\0") } } &&
                lists.any?(&:any?)
              raise PresetLoadError, "Section #{name} requires file paths or commands as lists of strings"
            end
          end
          validator = Atoms::SectionValidator.new
          raise PresetLoadError, validator.errors.join(", ") unless validator.validate_sections(sections)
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

        def collect(plan, sections)
          seen = {}
          commands = {}
          plan[:sections].each do |id|
            data = sections.fetch(id) { raise PresetLoadError, "Unknown required section #{id}" }
            data.fetch("files", []).each do |path|
              real = local_file(path)
              if seen.key?(real)
                plan[:duplicates] << "file #{path} in #{id}"
                next
              end
              size = File.size(real)
              raise PresetLoadError, "Required file #{path} exceeds #{@limit} bytes" if size > @limit
              seen[real] = {section: id, path: path, bytes: size}
            end
            data.fetch("commands", []).each_with_index do |command, index|
              label = {section: id, index: index + 1, bytes: nil}
              if commands.key?(command)
                plan[:duplicates] << "command #{index + 1} in #{id}"
              else
                commands[command] = label
              end
            end
          end
          plan[:files] = seen.values
          plan[:commands] = commands.values
          commands
        end

        def expand(plan, commands)
          if !@allow_commands && commands.any?
            raise PresetLoadError, "Commands are disabled for this context"
          end
          # Complete file validation before the first command can run.
          reader = Ace::Core::Molecules::FileAggregator.new(base_dir: @root, allowed_root: @root, max_size: @limit)
          result = reader.aggregate_files(plan[:files].map { |entry| entry[:path] })
          raise PresetLoadError, result[:errors].join(", ") unless result[:errors].empty?
          plan[:files].zip(result[:files]) do |entry, file|
            unless file && file[:content].valid_encoding?
              raise PresetLoadError, "Unreadable required file #{entry[:path]}"
            end
            entry.merge!(content: file[:content], bytes: file[:content].bytesize)
          end
          commands.each do |command, entry|
            result = Ace::Core::Atoms::CommandExecutor.execute(command, timeout: @timeout, cwd: @root)
            unless result[:success] && !result[:warning]
              reason = result[:warning] || result[:error] || "exit #{result[:exit_code]}"
              raise PresetLoadError, "Required command #{entry[:index]} in #{entry[:section]} failed (#{reason})"
            end
            output = result.fetch(:stdout).dup.force_encoding("UTF-8")
            unless output.valid_encoding? && !output.include?("\0")
              raise PresetLoadError, "Required command #{entry[:index]} in #{entry[:section]} returned invalid text"
            end
            entry.merge!(content: output, bytes: output.bytesize)
          end
        end

        def markdown(plan, preview)
          lines = ["# Project context", "Map: #{MAP}"]
          lines << "View: #{plan[:view]}" if plan[:view]
          lines << "Required sections: #{plan[:sections].join(', ')}"
          plan[:paths].each do |item|
            lines << "- #{item[:path]} (#{item[:status]}) #{item[:owners].join(', ')}"
          end
          lines << "## Navigation (open as needed)"
          plan[:navigation].each do |mod|
            reasons = plan[:selected][mod[:id]]
            status = reasons ? reasons.join(", ") : "omitted"
            lines << "- #{mod[:id]} [#{status}] #{mod[:description]} — #{mod[:paths].join(', ')}"
            links = mod[:links] - mod[:unavailable_links]
            lines << "  Links: #{links.join(', ')}" unless links.empty?
            lines << "  Unavailable links: #{mod[:unavailable_links].join(', ')}" if mod[:unavailable_links].any?
            lines << "  Views: #{mod[:views].join(', ')}" if mod[:views].any?
            lines << "  Contracts: #{mod[:contracts].join(', ')}" unless mod[:contracts].empty?
          end
          if plan[:unavailable_view].any?
            lines << "View unavailable (required sources only): #{plan[:unavailable_view].join(', ')}"
          end
          lines << "Duplicates: #{plan[:duplicates].join(', ')}" if plan[:duplicates].any?
          lines << (preview ? "## Selected sources (preview only)" : "## Required context")
          (plan[:files] + plan[:commands]).each do |entry|
            label = entry[:path] || "command #{entry[:index]}"
            size = entry[:bytes] ? "#{entry[:bytes]} bytes" : "unknown size"
            lines << "### #{entry[:section]} / #{label} (#{size})"
            lines << entry[:content] unless preview
          end
          lines.join("\n")
        end
      end
    end
  end
end
