# frozen_string_literal: true

require_relative "context_bundle"

module Ace
  module Bundle
    module Organisms
      # Inventory literal sources only. Never invoke the preset resolver, template
      # engine, protocol handlers, git or the command executor on a legacy project.
      class ContextProposal
        include Molecules::LocalContext

        PRESETS = ".ace/bundle/presets"
        LIMIT = 1024 * 1024

        def initialize(root:)
          @root = File.realpath(root)
        end

        def render(format: "markdown")
          raise PresetLoadError, "Use markdown or json for proposals" unless %w[markdown json].include?(format)
          loader = ContextBundle.new(root: @root)
          if loader.configured?
            loader.load(preview: true)
            raise PresetLoadError, "Map already active. Inspect it with --preview."
          end

          @rules = []
          @files = []
          @gaps = []
          retain("project guidance", "AGENTS.md") if present?("AGENTS.md")
          %w[project project-base].each { |name| inventory(name) }
          @gaps << "No required files identified. Choose a verified source for the core rules." if @files.empty?
          modules = workspaces
          docs = %w[README.md docs/tools.md docs/decisions.md docs/architecture.md docs/blueprint.md]
            .select { |path| available_link?(path) } - @files
          if docs.any?
            modules["documentation"] = {"description" => "Project references", "paths" => docs.dup, "links" => docs}
          end
          draft = {"bundle" => {
            "map" => {"required" => ["core"], "modules" => modules},
            "sections" => {"core" => {"files" => @files.uniq}}
          }}
          report = {status: "proposal", rules: @rules, gaps: @gaps, draft: draft}
          format == "json" ? JSON.pretty_generate(report) : markdown(draft)
        end

        private

        def present?(path)
          File.lstat(File.join(@root, path))
          true
        rescue Errno::ENOENT, Errno::ENOTDIR
          false
        end

        def read(path)
          file = local_file(path)
          data = File.read(file, LIMIT + 1).to_s.force_encoding("UTF-8")
          raise PresetLoadError, "Invalid or oversized metadata in #{path}" unless data.valid_encoding? && data.bytesize <= LIMIT
          data
        end

        def inventory(name)
          path = "#{PRESETS}/#{name}.md"
          unless present?(path)
            @gaps << "#{name}: no local preset. Check inherited rules." if name == "project"
            return
          end
          parts = read(path).split(/^---[ \t]*\r?$\n?/, 3)
          unless parts.size == 3 && parts.first.strip.empty?
            @gaps << "#{path}: inspect Markdown rules manually (no delimited frontmatter)."
            return
          end
          @gaps << "#{path} body: review guidance and extract required rules." unless parts.last.strip.empty?
          begin
            document = parse_document(parts[1], path)
          rescue PresetLoadError => e
            # Inventory only plain data, even if a preset allows symbols. Do not
            # relax loading for active maps or accept ambiguous duplicate keys.
            raise unless e.cause.is_a?(Psych::DisallowedClass) || e.cause.is_a?(Psych::BadAlias)
            @gaps << "#{path}: review unsupported frontmatter (#{e.cause.class}). Account for all sections manually."
            return
          end
          bundle = document["bundle"] if document.is_a?(Hash)
          unless bundle.is_a?(Hash) && bundle["sections"].is_a?(Hash) && !bundle["sections"].empty?
            @gaps << "#{path}: no usable bundle.sections. Verify inherited sources."
            return
          end
          (bundle.keys - %w[sections params embed_document_source]).each { |key| @gaps << "#{path}: review bundle.#{key}" }
          bundle["sections"].each { |id, section| inspect_section("#{path}#sections.#{id}", section) }
        end

        def inspect_section(origin, section)
          unless section.is_a?(Hash) && (section.keys - %w[title description compressor_mode]).any?
            @gaps << "#{origin}: empty or unsupported section"
            return
          end
          section.except("title", "description", "compressor_mode").each do |key, value|
            items = value.is_a?(Array) ? value : [value]
            @gaps << "#{origin}.#{key}: empty list" if items.empty?
            items.each_with_index do |item, index|
              source = "#{origin}.#{key}[#{index + 1}]"
              case key
              when "files" then retain(source, item)
              when "content"
                reason = item.to_s.lstrip.start_with?("TODO:") ? "starter placeholder" : "inline guidance"
                @gaps << "#{source}: #{reason}. Extract required rules to a reviewed core file."
              else
                @gaps << "#{source}: review manually before activation"
              end
            end
          end
        end

        def retain(origin, path)
          unless path.is_a?(String) && !path.match?(/[[:cntrl:]*?{}\[\]$%<>]/) && available_link?(path)
            @gaps << "#{origin}: unresolved file. Verify path, permissions and dynamic inputs."
            return
          end
          @files << path
          @rules << {from: origin, to: "core.files", path: path}
        end

        def workspaces
          modules = {}
          if present?("package.json")
            manifest = JSON.parse(read("package.json"))
            raise PresetLoadError, "Expected an object in package.json" unless manifest.is_a?(Hash)
            patterns = manifest.fetch("workspaces", [])
            patterns = patterns["packages"] if patterns.is_a?(Hash)
            raise PresetLoadError, "Expected a workspace list in package.json" unless patterns.is_a?(Array)
            patterns.each { |pattern| discover_pattern(pattern, modules) }
          end
          # Never evaluate gemspecs. Look only for conventional sibling packages.
          Dir.children(@root).sort.each do |name|
            next unless name.match?(/\A[\w-][\w.-]*\z/)
            next unless File.directory?(File.join(@root, name)) && !File.symlink?(File.join(@root, name))
            spec = "#{name}/#{name}.gemspec"
            next unless available_link?(spec)
            workspace(modules, name)["links"] << spec
          end
          modules
        rescue JSON::ParserError
          raise PresetLoadError, "Invalid JSON in package.json"
        end

        def workspace(modules, dir)
          modules["workspace:#{dir}"] ||= {
            "description" => dir, "paths" => ["#{dir}/**"],
            "links" => ["#{dir}/README.md"].select { |path| available_link?(path) }
          }
        end

        def discover_pattern(pattern, modules)
          unless pattern.is_a?(String) && pattern.match?(%r{\A[\w.-]+(?:/[\w.-]+)*(?:/\*)?\z}) &&
              (pattern.split("/") & %w[. ..]).empty?
            @gaps << "package.json: inspect unsupported workspace pattern #{pattern.inspect}"
            return
          end
          parent = pattern.delete_suffix("/*")
          root = File.join(@root, parent)
          unless File.directory?(root) && File.realpath(root).start_with?(File.join(@root, ""))
            @gaps << "package.json: unavailable workspace #{pattern}"
            return
          end
          directories = pattern == parent ? [parent] : Dir.children(root).sort.map { |child| "#{parent}/#{child}" }
          matched = false
          directories.each do |dir|
            child = File.join(@root, dir)
            next unless File.directory?(child)
            unless File.realpath(child).start_with?(File.join(@root, ""))
              @gaps << "package.json: workspace outside the project #{dir.inspect}"
              next
            end
            file = "#{dir}/package.json"
            next unless present?(file)
            unless dir.match?(%r{\A[\w./-]+\z}) && available_link?(file)
              @gaps << "package.json: inspect unavailable or unsupported workspace #{dir.inspect}"
              next
            end
            matched = true
            mod = workspace(modules, dir)
            mod["manifest"] = file
            mod["links"] = [file] | mod["links"]
          rescue Errno::EACCES, Errno::EPERM
            @gaps << "package.json: cannot inspect workspace #{dir.inspect}"
          end
          @gaps << "package.json: no workspace manifests in #{pattern}" unless matched
        end

        def markdown(draft)
          lines = ["# Context proposal (no files changed)", "## Required rules"]
          @rules.each { |item| lines << "- #{item[:from]} → #{item[:to]} (#{item[:path]})" }
          lines << "## Review before activation"
          @gaps.each { |gap| lines << "- #{gap}" }
          lines << "Check inherited presets, ownership and contract edges. Module links open on demand."
          lines << "Resolve all gaps before enabling #{ContextBundle::MAP}. Decline by leaving the project unchanged."
          lines.concat(["## Draft", "```yaml", YAML.dump(@gaps.empty? ? draft : {"draft" => draft}), "```"]).join("\n")
        end
      end
    end
  end
end
