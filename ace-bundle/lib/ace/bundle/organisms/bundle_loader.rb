# frozen_string_literal: true

require "pathname"
require "date"
require "json"
require "yaml"
require "ace/core"
require_relative "../molecules/bundle_merger"
require "ace/core/molecules/file_aggregator"
require "ace/core/molecules/output_formatter"
require "ace/support/fs"
require "ace/core/atoms/command_executor"
require "ace/core/atoms/template_parser"
require "ace/core/atoms/file_reader"
require "ace/git"
require_relative "../molecules/preset_manager"
require_relative "../molecules/section_processor"
require_relative "../molecules/section_formatter"
require_relative "../molecules/section_compressor"
require_relative "pr_bundle_loader"
require_relative "../models/bundle_data"
require_relative "../atoms/content_checker"
require_relative "../atoms/typo_detector"
require_relative "../molecules/protected_task_context"

module Ace
  module Bundle
    module Organisms
      # Main bundle loader that orchestrates preset loading using ace-core components
      class BundleLoader
        def initialize(options = {})
          @options = options
          @review_safe_mode = options[:allow_commands] == false || options["allow_commands"] == false
          @review_allowed_root = options[:allowed_root] || options["allowed_root"] || project_root if @review_safe_mode
          @allowed_protocol_files = []
          @template_dir = nil
          @preset_manager = Molecules::PresetManager.new(lazy: !@review_safe_mode) do |config|
            @loading_task ? normalize_bundle_sources(config) : config
          end
          @section_processor = Molecules::SectionProcessor.new
          @merger = Molecules::BundleMerger.new
          @file_aggregator = Ace::Core::Molecules::FileAggregator.new(
            max_size: options[:max_size],
            base_dir: options[:base_dir] || project_root,
            allowed_root: safe_allowed_root,
            allowed_paths: @allowed_protocol_files
          )
          @command_executor = Ace::Core::Atoms::CommandExecutor
          @output_formatter = Ace::Core::Molecules::OutputFormatter.new(
            options[:format] || "markdown-xml"
          )
        end

        def load_preset(preset_name)
          # Use composition-aware loading
          preset_sources_start = @preset_manager.used_source_files.length
          preset = @preset_manager.load_preset_with_composition(preset_name)

          # Handle errors from composition loading
          unless preset[:success]
            return Models::BundleData.new(
              preset_name: preset_name,
              metadata: {error: preset[:error]}
            )
          end

          # Merge params into options for processing
          params = preset.dig(:context, :params) || preset.dig(:context, "params") || {}
          merged_options = merge_params(params)

          # Process the preset bundle configuration
          begin
            bundle = load_from_preset_config(preset, merged_options)
          rescue Ace::Bundle::PresetLoadError => e
            # Handle errors from top-level preset processing (fail-fast behavior)
            return Models::BundleData.new(
              preset_name: preset_name,
              metadata: {error: e.message}
            )
          end
          bundle.metadata[:preset_name] = preset_name
          bundle.metadata[:output] = preset[:output]  # Store default output mode
          bundle.metadata[:compressor_mode] = preset[:compressor_mode] if preset[:compressor_mode]
          bundle.metadata[:compressor_source_scope] = preset[:compressor_source_scope] if preset[:compressor_source_scope]

          # Add composition metadata if preset was composed
          if preset[:composed]
            bundle.metadata[:composed] = true
            bundle.metadata[:composed_from] = preset[:composed_from]
          end

          format_preset_bundle(bundle, preset, params, merged_options)

          record_review_preset_sources!(bundle, since: preset_sources_start)
          include_review_section_sources!(bundle)

          bundle
        end

        def load_file(path)
          assert_allowed_file!(path)
          # Check if it's a template file
          content = begin
            File.read(path)
          rescue
            nil
          end

          # Treat as template if:
          # 1. TemplateParser recognizes it as a template, OR
          # 2. It has YAML frontmatter (starts with ---)
          is_template = content && (
            Ace::Core::Atoms::TemplateParser.template?(content) ||
            content.start_with?("---")
          )

          if is_template
            # Parse as template
            load_template(path)
          else
            # Load as regular file
            max_size = @options[:max_size] || Ace::Core::Atoms::FileReader::MAX_FILE_SIZE
            result = Ace::Core::Atoms::FileReader.read(path, max_size: max_size)

            bundle = Models::BundleData.new
            if result[:success]
              # Plain file inputs should emit readable content to stdout.
              # Keep content as primary payload and record source metadata.
              bundle.content = result[:content]
              bundle.source_files = [{path: path, content: result[:content]}] if @review_safe_mode
              bundle.metadata[:raw_content_for_auto_format] = bundle.content
              bundle.metadata[:source] = path
            else
              bundle.metadata[:error] = result[:error]
            end

            compress_bundle_sections(bundle)
            bundle
          end
        end

        def load_multiple_presets(preset_names)
          bundles = []
          warnings = []

          preset_names.each do |preset_name|
            # Use composition-aware loading for each preset
            preset_sources_start = @preset_manager.used_source_files.length
            preset = @preset_manager.load_preset_with_composition(preset_name)

            if preset[:success]
              params = preset.dig(:context, :params) || preset.dig(:context, "params") || {}
              merged_options = merge_params(params)
              bundle = load_from_preset_config(preset, merged_options)
              bundle.metadata[:preset_name] = preset_name
              bundle.metadata[:output] = preset[:output]  # Store preset's output mode

              # Add composition metadata if preset was composed
              if preset[:composed]
                bundle.metadata[:composed] = true
                bundle.metadata[:composed_from] = preset[:composed_from]
              end

              record_review_preset_sources!(bundle, since: preset_sources_start)
              format_preset_bundle(bundle, preset, params, merged_options) if @review_safe_mode

              bundles << bundle
            else
              # Log warning but continue with other presets
              warnings << "Warning: #{preset[:error]}"
              warn "Warning: #{preset[:error]}" if @options[:debug]
            end
          end

          # If no successful presets loaded, return error
          if bundles.empty?
            error_bundle = Models::BundleData.new(
              metadata: {
                error: "No valid presets loaded",
                warnings: warnings
              }
            )
            return error_bundle
          end

          # Merge all bundles
          merged = merge_bundles(bundles)
          merged.metadata[:warnings] = warnings if warnings.any?
          merged.metadata[:errors] = Array(merged.metadata[:errors]) + warnings if @review_safe_mode && warnings.any?

          merged
        end

        # Inspect configuration without loading files or executing commands
        # Returns a ContextData with just the merged configuration as YAML
        def inspect_config(inputs)
          require "yaml"

          # Load all inputs (presets and files) with composition
          configs = []
          warnings = []

          inputs.each do |input|
            # Auto-detect if it's a file or preset
            if File.exist?(input)
              # Load as file
              begin
                # Read file and parse config
                content = File.read(input)
                config = {}

                if input.match?(/\.ya?ml$/i)
                  # Date is permitted so bundle/frontmatter configs can round-trip
                  # ace-docs date-only fields without coercing them to strings.
                  config = YAML.safe_load(content, aliases: true, permitted_classes: [Symbol, Date]) || {}
                elsif has_frontmatter?(input)
                  if content =~ /\A---\s*\n(.*?)\n---\s*\n/m
                    # Keep Date aligned with YAML file parsing above for frontmatter
                    # sources that include ace-docs date-only metadata.
                    frontmatter = YAML.safe_load($1, aliases: true, permitted_classes: [Symbol, Date]) || {}
                    config = unwrap_bundle_config(frontmatter)
                  end
                end

                # Handle preset composition if file references presets
                preset_refs = config["presets"] || config[:presets]
                if preset_refs && !preset_refs.empty?
                  # Load all referenced presets first
                  preset_bundles = []
                  preset_refs.each do |preset_name|
                    preset = @preset_manager.load_preset_with_composition(preset_name)
                    if preset[:success]
                      preset_bundles << {bundle: preset[:bundle]}
                    else
                      warnings << "Failed to load preset '#{preset_name}' from file #{input}"
                    end
                  end

                  # Merge all presets + file config (file config last = file wins)
                  # Order: preset1, preset2, ..., file config
                  if preset_bundles.any?
                    merged = @preset_manager.send(:merge_preset_data, preset_bundles + [{bundle: config}])
                    config = merged[:bundle]
                  end

                  # Remove presets key from final config
                  config.delete("presets")
                  config.delete(:presets)
                end

                configs << {
                  success: true,
                  bundle: config,
                  name: File.basename(input),
                  source_file: input
                }
              rescue => e
                warnings << "Failed to load file #{input}: #{e.message}"
              end
            else
              # Load as preset
              preset = @preset_manager.load_preset_with_composition(input)
              if preset[:success]
                configs << preset
              else
                warnings << preset[:error]
              end
            end
          end

          # If no successful configs, return error
          if configs.empty?
            bundle = Models::BundleData.new
            bundle.metadata[:error] = "No valid inputs loaded"
            bundle.metadata[:warnings] = warnings
            return bundle
          end

          # Merge configurations (just the config, not content)
          merged_config = merge_preset_configurations(configs)

          # Add warnings if any
          merged_config[:warnings] = warnings if warnings.any?

          # Format as YAML
          yaml_output = YAML.dump(merged_config)

          # Create bundle with YAML content
          bundle = Models::BundleData.new
          bundle.content = yaml_output
          bundle.metadata[:inspect_mode] = true
          bundle.metadata[:inputs] = inputs

          bundle
        end

        def load_multiple(inputs)
          bundles = []

          inputs.each do |input|
            bundle = load_auto(input)
            bundle.metadata[:source_input] = input
            bundles << bundle
          end

          # Merge all bundles
          merge_bundles(bundles)
        end

        # Load multiple inputs (presets and files) and merge them
        # Maintains order of specification to allow proper override semantics
        def load_multiple_inputs(preset_names, file_paths, options = {})
          bundles = []
          warnings = []

          # Process presets
          preset_names.each do |preset_name|
            # Use composition-aware loading for each preset
            preset_sources_start = @preset_manager.used_source_files.length
            preset = @preset_manager.load_preset_with_composition(preset_name)

            if preset[:success]
              params = preset.dig(:context, :params) || preset.dig(:context, "params") || {}
              merged_options = merge_params(params)
              bundle = load_from_preset_config(preset, merged_options)
              bundle.metadata[:preset_name] = preset_name
              bundle.metadata[:source_type] = "preset"
              bundle.metadata[:output] = preset[:output]  # Store preset's output mode

              # Add composition metadata if preset was composed
              if preset[:composed]
                bundle.metadata[:composed] = true
                bundle.metadata[:composed_from] = preset[:composed_from]
              end

              record_review_preset_sources!(bundle, since: preset_sources_start)
              format_preset_bundle(bundle, preset, params, merged_options) if @review_safe_mode

              bundles << bundle
            else
              # Log warning but continue with other inputs
              warnings << "Warning: #{preset[:error]}"
              warn "Warning: #{preset[:error]}" if @options[:debug]
            end
          end

          # Process files
          file_paths.each do |file_path|
            bundle = load_file(file_path)
            bundle.metadata[:source_type] = "file"
            bundle.metadata[:source_path] = file_path
            bundles << bundle
          rescue => e
            warnings << "Warning: Failed to load file #{file_path}: #{e.message}"
            warn "Warning: Failed to load file #{file_path}: #{e.message}" if @options[:debug]
          end

          # Return error if all inputs failed
          if bundles.empty? && warnings.any?
            return Models::BundleData.new.tap do |c|
              c.metadata[:error] = "Failed to load any inputs"
              c.metadata[:errors] = warnings
              c.content = warnings.join("\n")
            end
          end

          # Merge all bundles (with proper order for overrides)
          merged_bundle = merge_bundles(bundles)

          # Add warnings to metadata if any
          merged_bundle.metadata[:warnings] = warnings if warnings.any?
          merged_bundle.metadata[:errors] = Array(merged_bundle.metadata[:errors]) + warnings if @review_safe_mode && warnings.any?

          merged_bundle
        end

        def load_auto(input)
          # Auto-detect input type
          # Strip whitespace to handle CLI arguments properly
          input = input.strip

          # Check for protocol first (e.g., wfi://,  guide://, task://)
          if input.match?(/\A[\w-]+:\/\//)
            return load_protocol(input)
          end

          if File.exist?(input)
            # It's a file
            load_file(input)
          elsif input.match?(/\A[\w-]+\z/)
            # Looks like a preset name
            load_preset(input)
          elsif input.include?("files:") || input.include?("commands:") || input.include?("include:") || input.include?("diffs:") || input.include?("presets:") || input.include?("pr:")
            # Looks like inline YAML
            load_inline_yaml(input)
          elsif File.exist?(input)
            # Try as file first, then preset
            load_file(input)
          else
            load_preset(input)
          end
        end

        def load_inline_yaml(yaml_string)
          require "yaml"
          # Inline bundle YAML accepts Date for the same reason as file/frontmatter
          # loading: ace-docs date-only metadata may deserialize to Date.
          config = YAML.safe_load(yaml_string, aliases: true, permitted_classes: [Symbol, Date])
          # Unwrap 'bundle' key if present (typed subjects use nested structure)
          # This allows both flat configs (diffs: [...]) and nested (bundle: { diffs: [...] })
          template_config = unwrap_bundle_config(config)
          bundle = process_template_config(template_config)
          # Process PR references if present (uses same unwrapped config)
          pr_processed = process_pr_config(bundle, template_config, @options)
          # Re-format bundle if PR processing added sections
          # Note: process_template_config already formats files/diffs/commands into bundle.content
          # We only need to re-format if process_pr_config added new sections (PR diffs)
          # If PR had no changes or failed, has_sections? returns false and we keep existing content
          if bundle.has_sections? || pr_processed
            format = config["format"] || @options[:format] || "markdown-xml"
            format_bundle(bundle, format)
          end
          bundle
        rescue => e
          bundle = Models::BundleData.new
          bundle.metadata[:error] = "Failed to parse inline YAML: #{e.message}"
          bundle
        end

        def load_template(path)
          assert_allowed_file!(path)
          preset_sources_start = @preset_manager.used_source_files.length
          # Track the template file's directory for resolving ./ relative paths
          @template_dir = File.dirname(File.expand_path(path))

          # Read template file (preserve original for workflow fallback)
          original_content = File.read(path)
          template_content = original_content

          # Extract and strip frontmatter if present
          frontmatter = {}
          frontmatter_yaml = nil
          if template_content =~ /\A---\s*\n(.*?)\n---\s*\n/m
            frontmatter_text = $1
            frontmatter_yaml = frontmatter_text  # Store original YAML for output
            begin
              require "yaml"
              # Workflow/template frontmatter can include date-only ace-docs fields,
              # so Date remains an explicit safe-load allowance here as well.
              permitted = @loading_task ? [Symbol, Date, Time] : [Symbol, Date]
              frontmatter = YAML.safe_load(frontmatter_text, aliases: true, permitted_classes: permitted) || {}
              if @loading_task && !frontmatter.is_a?(Hash)
                raise Ace::Bundle::Error, "Expected a task frontmatter mapping"
              end
              frontmatter = {} unless frontmatter.is_a?(Hash)
              # Remove frontmatter from content for processing
              template_content = template_content.sub(/\A---\s*\n.*?\n---\s*\n/m, "")
            rescue Psych::SyntaxError
              raise if @loading_task

              # Invalid YAML, ignore frontmatter
              frontmatter_yaml = nil
            end
          end

          if @loading_task
            if original_content.start_with?("---") && !frontmatter_yaml
              raise Ace::Bundle::Error, "Malformed task frontmatter"
            end
            raise Ace::Bundle::Error, "Missing task body" if template_content.strip.empty?

            return task_bundle(path, original_content, frontmatter)
          end

          # Check if frontmatter contains config directly (via 'bundle' key or template config keys)
          # This is the newer pattern for workflow files
          if frontmatter["bundle"].is_a?(Hash) ||
              (frontmatter.keys & %w[preset presets files commands include exclude diffs]).any?
            # Use frontmatter as the main config
            config = unwrap_bundle_config(frontmatter)
            config = normalize_bundle_sources(config)

            # Merge params into options if present
            params = config["params"]
            if params.is_a?(Hash)
              @options = merge_params(params)
            end

            # Handle preset/presets keys from frontmatter
            preset_names = []
            if frontmatter["preset"] && !frontmatter["preset"].to_s.strip.empty?
              preset_names << frontmatter["preset"].to_s.strip
            end
            if frontmatter["presets"] && frontmatter["presets"].is_a?(Array)
              preset_names += frontmatter["presets"].compact.map(&:to_s).map(&:strip)
            end

            if preset_names.any?
              existing_presets = config["presets"] || []
              config["presets"] = preset_names + existing_presets
            end

            # Apply CLI overrides to config (CLI takes precedence)
            config = apply_cli_overrides(config)

            # Process presets from frontmatter
            preset_error = nil
            preset_names_loaded = []
            if config["presets"] && config["presets"].any?
              begin
                preset_names_loaded = config["presets"].dup
                config = process_top_level_presets(config)
              rescue Ace::Bundle::PresetLoadError => e
                preset_error = e.message
                warn "Warning: #{e.message}" if @options[:debug]
                config.delete("presets")
                config.delete(:presets)
              end
            end

            # Process the config (loads embedded files from bundle.files)
            bundle = process_template_config(config)

            bundle.metadata[:presets] = preset_names_loaded if preset_names_loaded.any?
            bundle.metadata[:preset_error] = preset_error if preset_error

            # Process base content if present (for template files with context.base)
            process_base_content(bundle, config, @options)

            # Process PR references (context.pr)
            process_pr_config(bundle, config, @options)

            # Process sections if present (same as preset loading)
            preset_like_config = {"bundle" => config}
            if @section_processor.has_sections?(preset_like_config)
              sections = @section_processor.process_sections(preset_like_config, @preset_manager)
              bundle.sections = sections

              # Process content for each section
              sections.each do |section_name, section_data|
                process_section_content(bundle, section_name, section_data, @options, config)
              end
            end

            # Track base resolution before metadata reset (metadata gets replaced below)
            resolved = bundle.metadata[:base_type] ? bundle.content : nil
            base_path = bundle.metadata[:base_path]
            base_content_resolved = resolved.to_s.strip.empty? ? nil : resolved

            # Replace metadata with original frontmatter (keep it unmodified)
            # Convert string keys to symbols for consistency
            processing_errors = Array(bundle.metadata[:errors])
            if @review_safe_mode
              processing_errors << bundle.metadata[:preset_error] if bundle.metadata[:preset_error]
              processing_errors << bundle.metadata[:base_error] if bundle.metadata[:base_error] && !processing_errors.include?(bundle.metadata[:base_error])
            end
            bundle.metadata = {}
            frontmatter.each do |key, value|
              bundle.metadata[key.to_sym] = value
            end
            bundle.metadata[:base_path] = base_path if base_path
            bundle.metadata[:errors] = processing_errors if processing_errors.any?
            record_review_preset_sources!(bundle, since: preset_sources_start)
            # Store original YAML for output formatting
            bundle.metadata[:frontmatter_yaml] = frontmatter_yaml if frontmatter_yaml

            # If embed_document_source is true, store original document and keep embedded files separate
            if config["embed_document_source"]
              # base replaces the source document for embedding
              bundle.content = if base_content_resolved
                base_content_resolved
              else
                [original_content, (bundle.content if bundle.source_files.any? && bundle.has_sections?)].compact.join("\n\n")
              end

              # bundle.files already has embedded files from process_template_config
              # Don't add source to files array - it will be output as raw content

              # Format and return
              format = config["format"] || @options[:format] || "markdown-xml"
              format_bundle(bundle, format)
              bundle.metadata[:rendered_format] = format
              return record_review_template_source!(bundle, path, original_content)
            end

            # Format bundle before returning (same as preset loading)
            format = config["format"] || @options[:format] || "markdown-xml"
            format_bundle(bundle, format)
            bundle.metadata[:rendered_format] = format

            return record_review_template_source!(bundle, path, original_content)
          end

          # Check if this is plain markdown with metadata-only frontmatter
          # (e.g., workflow files with description/allowed-tools but no context config)
          if frontmatter.any?
            bundle = load_plain_markdown(original_content, frontmatter, path)
            return record_review_template_source!(bundle, path, original_content)
          end

          # Otherwise, parse template configuration from body
          parse_result = Ace::Core::Atoms::TemplateParser.parse(template_content)

          unless parse_result[:success]
            bundle = Models::BundleData.new
            bundle.metadata[:error] = parse_result[:error]
            return record_review_template_source!(bundle, path, original_content)
          end

          config = parse_result[:config]

          # Merge frontmatter into config (frontmatter has lower priority)
          config = frontmatter.merge(config) if frontmatter.any?

          # Process files and commands from template
          bundle = process_template_config(config)

          # Add frontmatter to metadata for reference
          bundle.metadata[:frontmatter] = frontmatter if frontmatter.any?

          record_review_template_source!(bundle, path, original_content)
        end

        def load_from_config(config)
          # If config has a template path, load from template instead
          if config[:template] && File.exist?(config[:template])
            return load_template(config[:template])
          end

          bundle = Models::BundleData.new(
            preset_name: config[:name],
            metadata: config[:metadata] || {}
          )

          # Use file aggregator for include patterns
          if config[:include] && config[:include].any?
            aggregator = Ace::Core::Molecules::FileAggregator.new(
              max_size: @options[:max_size],
              base_dir: @options[:base_dir] || project_root,
              allowed_root: safe_allowed_root,
              allowed_paths: @allowed_protocol_files,
              exclude: config[:exclude] || []
            )

            result = aggregator.aggregate(config[:include])

            # Add files to bundle
            result[:files].each do |file_info|
              bundle.add_file(file_info[:path], file_info[:content])
            end

            # Add errors if any
            result[:errors].each do |error|
              bundle.metadata[:errors] ||= []
              bundle.metadata[:errors] << error
            end
          end

          # Format output
          format_bundle(bundle, config[:format])
        end

        def load_from_preset_config(preset, options)
          bundle_config = preset[:bundle] || {}
          bundle_config = normalize_bundle_sources(bundle_config)

          # Apply CLI overrides to context config (CLI takes precedence)
          bundle_config = apply_cli_overrides(bundle_config)

          # Process top-level preset references (context.presets)
          # This merges files, commands, and params from referenced presets
          bundle_config = process_top_level_presets(bundle_config)

          preset[:bundle] = bundle_config

          bundle = Models::BundleData.new(
            preset_name: preset[:name],
            metadata: preset[:metadata] || {}
          )

          # Process base content if present
          process_base_content(bundle, bundle_config, options)

          # Process sections (legacy non-section preset formats are no longer supported)
          raise Ace::Bundle::PresetLoadError, "Preset '#{preset[:name]}' must define bundle sections" unless @section_processor.has_sections?(preset)

          sections = @section_processor.process_sections(preset, @preset_manager)
          bundle.sections = sections

          # Process content for each section
          sections.each do |section_name, section_data|
            process_section_content(bundle, section_name, section_data, options, bundle_config)
          end

          # Process top-level PR references
          # Called after section processing so PR diffs merge into existing sections
          process_pr_config(bundle, bundle_config, options)

          # If embed_document_source is true, set content to trigger XML formatting
          if bundle_config["embed_document_source"] && preset[:body] && !preset[:body].empty?
            bundle.content = [bundle.content, preset[:body]].reject(&:empty?).join("\n\n")
          elsif preset[:body] && !preset[:body].empty?
            # Add preset body to metadata (old behavior for non-embedded)
            bundle.metadata[:preset_content] = preset[:body]
          end

          bundle
        end

        # Compose a file configuration with referenced presets
        def compose_file_with_presets(file_data)
          preset_names = file_data[:presets] || []
          return file_data if preset_names.empty?

          # Load all referenced presets first
          base_bundle = file_data[:bundle]
          composed_from = [file_data[:name]]
          preset_bundles = []

          preset_names.each do |preset_name|
            preset = @preset_manager.load_preset_with_composition(preset_name)
            if preset[:success]
              preset_bundle = preset[:bundle]
              preset_bundles << {bundle: preset_bundle}
              composed_from << preset_name
              composed_from.concat(preset[:composed_from]) if preset[:composed_from]
            elsif @options[:debug]
              warn "Warning: Failed to load preset '#{preset_name}' referenced in file"
            end
          end

          # Merge all presets + file bundle (file bundle last = file wins)
          # Order: preset1, preset2, ..., file bundle
          if preset_bundles.any?
            merged = @preset_manager.send(:merge_preset_data, preset_bundles + [{bundle: base_bundle}])
            base_bundle = merged[:bundle]
          end

          # Remove presets key from bundle (it's metadata, already processed)
          base_bundle.delete("presets")
          base_bundle.delete(:presets)

          file_data[:bundle] = base_bundle
          file_data[:composed] = true
          file_data[:composed_from] = composed_from.uniq
          file_data
        end

        private

        # Unwrap bundle configuration from wrapper if present
        # Handles both nested (bundle: { ... }) and flat ({ ... }) formats
        # @param config [Hash] Configuration hash, possibly with 'bundle' key
        # @return [Hash] The bundle configuration
        def unwrap_bundle_config(config)
          config["bundle"] || config
        end

        # Apply CLI overrides to configuration
        # CLI options take precedence over frontmatter/config settings
        #
        # This method is called at multiple points in the loading pipeline to ensure
        # CLI flags consistently override configuration at all entry points:
        # - load_template: For files with frontmatter
        # - load_from_preset_config: For preset-based loading
        # - process_template_config: For template processing
        def apply_cli_overrides(config)
          config ||= {}  # Guard against nil config
          if @options[:embed_source]
            config.merge("embed_document_source" => true)
          else
            config
          end
        end

        # Process top-level preset references in bundle configuration
        #
        # When a preset or file has `bundle: presets: [preset-name]` at the top level,
        # this method loads each referenced preset and merges their content (files,
        # commands, params) into the current configuration.
        #
        # Merge order: referenced presets first, then current config (current wins).
        # This is consistent with section-based preset handling.
        #
        # @param bundle_config [Hash] The bundle configuration to process
        # @return [Hash] Merged configuration with preset content incorporated
        def process_top_level_presets(bundle_config)
          return bundle_config unless bundle_config

          preset_refs = bundle_config["presets"] || bundle_config[:presets]
          return bundle_config unless preset_refs&.any?

          # Load all referenced presets, collecting any errors
          preset_bundles = []
          errors = []

          preset_refs.each do |preset_name|
            preset = @preset_manager.load_preset_with_composition(preset_name)
            if preset[:success]
              yield preset[:body] if block_given? && !preset[:body].to_s.empty?
              preset_bundle = preset[:bundle]
              preset_bundles << {bundle: preset_bundle}
            else
              errors << "#{preset_name}: #{preset[:error]}"
            end
          end

          # Fail fast if any referenced preset failed to load
          if errors.any?
            raise Ace::Bundle::PresetLoadError, "Failed to load referenced presets: #{errors.join("; ")}"
          end

          return bundle_config unless preset_bundles.any?

          # Merge: referenced presets first, then current config (current wins)
          merged = @preset_manager.merge_preset_data(preset_bundles + [{bundle: bundle_config}])
          merged_config = merged[:bundle]

          # Remove presets key from merged config (already processed)
          merged_config.delete("presets")
          merged_config.delete(:presets)

          merged_config
        end

        # Check if a file has YAML frontmatter
        def has_frontmatter?(path)
          return false unless File.exist?(path)
          content = begin
            File.read(path, 100)
          rescue
            ""
          end  # Read only beginning
          content.start_with?("---\n", "---\r\n")
        end

        # Merge preset configurations (just config data, not content)
        def merge_preset_configurations(presets)
          merged = {
            "description" => nil,
            "bundle" => {
              "params" => {},
              "files" => [],
              "commands" => []
            }
          }

          presets.each do |preset|
            # Merge description (last wins)
            merged["description"] = preset[:description] if preset[:description]

            # Merge bundle configuration
            if preset[:bundle]
              bundle_config = preset[:bundle]

              # Merge params
              if bundle_config["params"]
                merged["bundle"]["params"].merge!(bundle_config["params"])
              end

              # Merge files
              if bundle_config["files"]
                merged["bundle"]["files"].concat(bundle_config["files"])
              end

              # Merge commands
              if bundle_config["commands"]
                merged["bundle"]["commands"].concat(bundle_config["commands"])
              end

              # Copy other bundle keys (embed_document_source, etc.)
              bundle_config.each do |key, value|
                next if %w[params files commands presets].include?(key)
                merged["bundle"][key] = value
              end
            end
          end

          # Deduplicate arrays
          merged["bundle"]["files"].uniq!
          merged["bundle"]["commands"].uniq!

          merged
        end

        def merge_bundles(bundles)
          return Models::BundleData.new if bundles.empty?

          if @review_safe_mode
            contents = bundles.map(&:content).reject(&:empty?)
            preset_formats = bundles.map { |bundle| bundle.metadata[:rendered_format] }.compact.uniq
            format = @options[:format] || @options["format"] ||
              ((preset_formats.first if preset_formats.size == 1) || "markdown-xml")
            merged_content = case format
            when "json"
              JSON.pretty_generate("bundles" => contents)
            when "yaml"
              YAML.dump("bundles" => contents)
            when "xml"
              entries = contents.map { |content| "<bundle><![CDATA[#{content.gsub("]]>", "]]]]><![CDATA[>")}]]></bundle>" }
              "<bundles>\n#{entries.join("\n")}\n</bundles>"
            else
              contents.join("\n\n")
            end
            merged_sections = if bundles.size == 1
              bundles.first.sections
            else
              bundles.each_with_index.each_with_object({}) do |(bundle, index), sections|
                bundle.sections.each { |name, section| sections["#{index + 1}:#{name}"] = section }
              end
            end
            result = Models::BundleData.new(
              content: merged_content,
              sections: merged_sections,
              metadata: {
                merged: true,
                total_bundles: bundles.size,
                sources: bundles.map { |bundle| bundle.metadata[:preset_name] || bundle.metadata[:source_path] || bundle.metadata[:source_input] }.compact,
                errors: bundles.flat_map do |bundle|
                  Array(bundle.metadata[:errors]) + Array(bundle.metadata[:error]) + Array(bundle.metadata[:warnings])
                end,
                preset_source_files: bundles.flat_map { |bundle| Array(bundle.metadata[:preset_source_files]) }.uniq,
                preset_sources: bundles.flat_map { |bundle| Array(bundle.metadata[:preset_sources]) }.uniq
              }
            )
            result.source_files = bundles.flat_map do |bundle|
              bundle.source_files +
                bundle.sections.values.flat_map { |section| Array(section[:_processed_files]) }
            end.uniq { |file| [file[:path], file[:content]] }
            # Inputs are already formatted. Preserve each complete payload while
            # keeping the requested outer format parseable.
            return result
          end

          # Single context with actual processed section content: preserve sections
          # This handles presets with explicit `sections:` that have real content
          if bundles.size == 1 && has_processed_section_content?(bundles.first)
            result = bundles.first
            result.metadata[:merged] = true
            result.metadata[:total_bundles] = 1
            result.metadata[:sources] = [result.metadata[:preset_name] || result.metadata[:source_path] || result.metadata[:source_input]].compact
            return format_bundle(result, @options[:format] || "markdown-xml")
          end

          # Default path: use original merge logic for backward compatibility
          # This creates a new bundle without sections (uses OutputFormatter with metadata)
          bundle_hashes = bundles.map do |bundle|
            {
              files: bundle.files,
              metadata: bundle.metadata,
              preset_name: bundle.metadata[:preset_name],
              source_input: bundle.metadata[:source_input],
              errors: bundle.metadata[:errors] || []
            }
          end

          merged = @merger.merge_bundles(bundle_hashes)

          result = Models::BundleData.new(
            metadata: merged[:metadata] || {}
          )

          merged[:files]&.each do |file|
            result.add_file(file[:path], file[:content])
          end

          result.metadata[:merged] = true
          result.metadata[:total_bundles] = merged[:total_bundles]
          result.metadata[:sources] = merged[:sources]
          result.metadata[:errors] = merged[:errors] if merged[:errors]&.any?
          result.metadata[:preset_source_files] = bundles.flat_map { |bundle| Array(bundle.metadata[:preset_source_files]) }.uniq
          result.metadata[:preset_sources] = bundles.flat_map { |bundle| Array(bundle.metadata[:preset_sources]) }.uniq
          result.source_files = bundles.flat_map(&:source_files)

          format_bundle(result, @options[:format] || "markdown-xml")
        end

        # Check if bundle has sections with actual processed content
        # Returns true if sections have _processed_files, _processed_commands, or _processed_diffs
        # Note: Section data is normalized to symbol keys by SectionProcessor
        def has_processed_section_content?(bundle)
          return false unless bundle.has_sections?

          bundle.sections.any? do |_name, data|
            processed_files = data[:_processed_files] || []
            processed_commands = data[:_processed_commands] || []
            processed_diffs = data[:_processed_diffs] || []
            processed_files.any? || processed_commands.any? || processed_diffs.any?
          end
        end

        def process_template_config(config)
          config = normalize_bundle_sources(config)

          # Apply CLI overrides to config (CLI takes precedence)
          config = apply_cli_overrides(config)

          data = collect_template_inputs(config)

          # Format output
          formatter = Ace::Core::Molecules::OutputFormatter.new(
            config["format"] || @options[:format] || "markdown-xml"
          )
          formatted_content = formatter.format(data)

          # Create bundle with formatted content
          bundle = Models::BundleData.new(metadata: data[:metadata])
          bundle.metadata[:errors] = data[:errors] if data[:errors].any?
          bundle.content = formatted_content
          bundle.commands = data[:commands]
          bundle.source_files = data[:files]

          # Store individual files if embed_document_source is true
          if config["embed_document_source"]
            data[:files].each do |file_info|
              bundle.add_file(file_info[:path], file_info[:content])
            end
          end

          bundle
        end

        def collect_template_inputs(config)
          data = {
            files: [],
            commands: [],
            errors: [],
            metadata: config.slice("format", "embed_document_source")
          }

          # Process files
          if config["files"] && config["files"].any?
            # Resolve any protocol references (e.g., wfi://workflow-name)
            source_inputs = resolve_file_inputs(config["files"]) do |file_ref|
              if required_sources?
                data[:errors] << "Unresolved file source: #{file_ref}"
              end
            end
            resolved_files = source_inputs.filter_map { |entry| entry[:path] }
            missing_sources = missing_required_sources(resolved_files, base_dir: @options[:base_dir] || project_root,
              exclude: config["exclude"] || [])
            missing_sources.each do |pattern|
              data[:errors] << "Unmatched required file pattern: #{pattern}"
            end

            aggregator = Ace::Core::Molecules::FileAggregator.new(
              max_size: config["max_size"] || @options[:max_size],
              base_dir: @options[:base_dir] || project_root,
              allowed_root: safe_allowed_root,
              allowed_paths: @allowed_protocol_files,
              exclude: config["exclude"] || []
            )

            result = aggregate_file_inputs(source_inputs, missing_sources, aggregator)
            data[:files] = result[:files]
            data[:errors].concat(result[:errors])
          end

          # Process include patterns (similar to files)
          if config["include"] && config["include"].any?
            if required_sources?
              config["include"].each do |pattern|
                if Ace::Core::Atoms::GlobExpander.expand_with_exclusions(pattern,
                  base_dir: @options[:base_dir] || project_root,
                  exclude: config["exclude"] || []).empty?
                  data[:errors] << "Unmatched required include pattern: #{pattern}"
                end
              end
            end
            aggregator = Ace::Core::Molecules::FileAggregator.new(
              max_size: config["max_size"] || @options[:max_size],
              base_dir: @options[:base_dir] || project_root,
              allowed_root: safe_allowed_root,
              allowed_paths: @allowed_protocol_files,
              exclude: config["exclude"] || []
            )

            result = aggregator.aggregate(config["include"])
            data[:files].concat(result[:files])
            data[:errors].concat(result[:errors])
          end

          # Process commands
          if config["commands"] && config["commands"].any?
            reject_untrusted_commands!
            timeout = config["timeout"] || @options[:timeout] || 30
            config["commands"].each do |command|
              cmd_result = execute_bundle_command(command, timeout)
              data[:commands] << {
                command: command,
                output: cmd_result[:stdout],
                success: cmd_result[:success],
                error: cmd_result[:error]
              }
            end
          end

          # Process diffs
          if config["diffs"] && config["diffs"].any?
            reject_untrusted_diff_sources!
            data[:diffs] ||= []
            diff_paths = config["paths"] || config[:paths] || []
            config["diffs"].each do |diff_range|
              result = generate_diff_safe(diff_range, paths: diff_paths)
              data[:diffs] << result.slice(:range, :paths, :output, :success, :error, :error_type)

              unless result[:success]
                error_prefix = (result[:error_type] == :git_error) ? "Git diff failed" : "Invalid diff range"
                data[:errors] << "#{error_prefix} for '#{diff_range}': #{result[:error]}"
              end
            end
          end

          data
        end

        def normalize_bundle_sources(config)
          return config unless config.is_a?(Hash)

          sources = config["sources"] || config[:sources]
          if @loading_task && config.key?("sources")
            raise Ace::Bundle::Error, "Expected a list in task bundle sources" unless sources.is_a?(Array)

            sources.each_with_index do |entry, index|
              next if entry.is_a?(String) && !entry.strip.empty?
              next if entry.is_a?(Hash) && entry.size == 1 && %w[file command preset].include?(entry.keys.first) &&
                entry.values.first.is_a?(String) && !entry.values.first.strip.empty?

              raise Ace::Bundle::Error, "Invalid task bundle sources[#{index}]"
            end
          end
          return config unless sources.is_a?(Array) && sources.any?

          normalized = config.dup
          files = Array(normalized["files"] || normalized[:files]).dup
          commands = Array(normalized["commands"] || normalized[:commands]).dup
          presets = Array(normalized["presets"] || normalized[:presets]).dup

          sources.each do |source|
            case source
            when Hash
              source_file = source["file"] || source[:file]
              source_command = source["command"] || source[:command]
              source_preset = source["preset"] || source[:preset]
              files << source_file if source_file
              commands << source_command if source_command
              presets << source_preset if source_preset
            when String
              files << source
            end
          end

          normalized["files"] = files.compact.uniq if files.any?
          normalized["commands"] = commands.compact.uniq if commands.any?
          normalized["presets"] = presets.compact.uniq if presets.any?
          normalized.delete("sources")
          normalized.delete(:sources)
          normalized
        end

        def format_preset_bundle(bundle, preset, params, merged_options)
          explicit = preset[:format] || params["format"] || params[:format] || merged_options[:format]
          format = explicit || (preset.dig(:context, "embed_document_source") ? "markdown-xml" : "markdown")
          format_bundle(bundle, format)
          bundle.metadata[:rendered_format] = format
          bundle
        end

        def format_bundle(bundle, format)
          bundle.metadata[:raw_content_for_auto_format] = bundle.content

          # Apply compression before formatting (if enabled)
          compress_bundle_sections(bundle)

          case format
          when "markdown", "yaml", "xml", "markdown-xml", "json"
            # Use SectionFormatter if bundle has sections, otherwise fallback to OutputFormatter
            if bundle.has_sections?
              formatter = Molecules::SectionFormatter.new(format)
              bundle.content = formatter.format_with_sections(bundle)
            else
              # Use OutputFormatter for legacy bundles
              data = {
                files: bundle.files,
                metadata: bundle.metadata.dup,
                commands: bundle.commands,
                content: bundle.content
              }

              # Include preset_name at the top level for YAML format
              if bundle.metadata[:preset_name]
                data[:preset_name] = bundle.metadata[:preset_name]
              end

              formatter = Ace::Core::Molecules::OutputFormatter.new(format)
              bundle.content = formatter.format(data)
            end
          end

          # Post-format: compress rendered content for section bundles where
          # section-level compression was not applicable (sections had commands/diffs
          # but no files, so _processed_files was empty)
          compress_rendered_bundle(bundle)

          bundle
        end

        def compress_bundle_sections(bundle)
          # PR review validates file provenance after rendering. Never send
          # unvalidated review sources to a model-backed compressor here.
          return if @review_safe_mode

          # --compressor off: absolute kill switch
          return if @options[:compressor]&.to_s == "off"

          # Resolve mode: CLI > preset > config > "exact"
          compressor_mode = @options[:compressor_mode]&.to_s
          compressor_mode = bundle.metadata[:compressor_mode]&.to_s if compressor_mode.nil? || compressor_mode.empty?
          compressor_mode = Ace::Bundle.compressor_mode if compressor_mode.nil? || compressor_mode.empty?
          compressor_mode = "exact" if compressor_mode.nil? || compressor_mode.empty?

          # Resolve source_scope: CLI > preset > config > "off"
          source_scope = @options[:compressor_source_scope]&.to_s
          source_scope = bundle.metadata[:compressor_source_scope]&.to_s if source_scope.nil? || source_scope.empty?
          source_scope = Ace::Bundle.compressor_source_scope if source_scope.nil? || source_scope.empty?

          # --compressor on: force-enable if scope resolved to "off"
          if @options[:compressor]&.to_s == "on" && (source_scope.nil? || source_scope.empty? || source_scope == "off")
            source_scope = "per-source"
          end

          return if source_scope.nil? || source_scope.empty? || source_scope == "off"
          source_scope = "per-source" if %w[true on yes].include?(source_scope)

          require "ace/compressor"
          compressor = Molecules::SectionCompressor.new(default_mode: source_scope, compressor_mode: compressor_mode)
          compressor.call(bundle)
        end

        # Compress rendered bundle content in-memory for section bundles where
        # section-level compression was a no-op (no _processed_files to compress).
        # This handles template bundles with command-only/diff-only sections.
        def compress_rendered_bundle(bundle)
          return if @review_safe_mode

          return unless bundle.has_sections?
          return if bundle.metadata[:compressed]
          return if sections_have_processed_files?(bundle)

          # --compressor off: absolute kill switch
          return if @options[:compressor]&.to_s == "off"

          # Resolve compressor_mode: CLI > preset > config > "exact"
          compressor_mode = @options[:compressor_mode]&.to_s
          compressor_mode = bundle.metadata[:compressor_mode]&.to_s if compressor_mode.nil? || compressor_mode.empty?
          compressor_mode = Ace::Bundle.compressor_mode if compressor_mode.nil? || compressor_mode.empty?
          compressor_mode = "exact" if compressor_mode.nil? || compressor_mode.empty?

          # Resolve source_scope: CLI > preset > config > "off"
          source_scope = @options[:compressor_source_scope]&.to_s
          source_scope = bundle.metadata[:compressor_source_scope]&.to_s if source_scope.nil? || source_scope.empty?
          source_scope = Ace::Bundle.compressor_source_scope if source_scope.nil? || source_scope.empty?

          # --compressor on: force-enable if scope resolved to "off"
          if @options[:compressor]&.to_s == "on" && (source_scope.nil? || source_scope.empty? || source_scope == "off")
            source_scope = "per-source"
          end

          return if source_scope.nil? || source_scope.empty? || source_scope == "off"

          content = bundle.content.to_s
          return if content.strip.empty?

          original_bytes = content.bytesize
          original_lines = content.lines.count

          require "ace/compressor"
          label = bundle.metadata[:source]&.to_s || "bundle.md"
          compressed = Ace::Compressor.compress_text(content, label: label, mode: compressor_mode)
          bundle.content = compressed
          bundle.metadata[:compressed] = true

          if original_bytes > 0 && compressed.bytesize != original_bytes
            bundle.metadata[:compression_stats] = {
              original_bytes: original_bytes,
              compressed_bytes: compressed.bytesize,
              original_lines: original_lines,
              compressed_lines: compressed.lines.count
            }
          end
        end

        def sections_have_processed_files?(bundle)
          return false unless bundle.has_sections?

          bundle.sections.any? { |_, data| data[:_processed_files]&.any? }
        end

        def load_protocol(protocol_ref)
          if (text = protected_task_text(protocol_ref))
            bundle = Models::BundleData.new(content: text, metadata: {protocol_ref: protocol_ref, protected_prepared: true})
            bundle.source_files << {path: protocol_ref, content: text}
            return bundle
          end
          # Resolve protocol using ace-nav
          resolved_path = resolve_protocol(protocol_ref, protected_checked: true)

          if resolved_path && File.exist?(resolved_path)
            return load_ordinary_task(protocol_ref, resolved_path) if protocol_ref.start_with?("task://")

            load_file(resolved_path)
          else
            # Protocol resolution failed - log warning for debugging
            warn "Warning: Failed to resolve protocol '#{protocol_ref}'" if @options[:debug]
            bundle = Models::BundleData.new
            bundle.metadata[:error] = "Failed to resolve protocol: #{protocol_ref}"
            bundle.metadata[:protocol_ref] = protocol_ref
            bundle
          end
        end

        # Task loads require both the verbatim specification and every declared
        # input. Scope strictness to this load, even if a loader is reused.
        def load_ordinary_task(reference, path)
          previous = [@loading_task, @options, @template_dir]
          @loading_task = true
          @options = @options.merge(compressor: "off")
          load_template(path)
        rescue Ace::Bundle::Error, Psych::Exception, SystemCallError => e
          Models::BundleData.new(metadata: {error: "Failed to load #{reference}: #{e.message}", protocol_ref: reference})
        ensure
          @loading_task, @options, @template_dir = previous
        end

        def task_bundle(path, text, frontmatter)
          config = frontmatter.fetch("bundle", frontmatter)
          raise Ace::Bundle::Error, "Expected a task bundle mapping" unless config.is_a?(Hash)

          config = normalize_bundle_sources(config.dup)
          presets = Array(frontmatter["preset"]) + Array(frontmatter["presets"])
          presets += Array(config["preset"]) + Array(config["presets"])
          config["presets"] = presets.uniq
          preamble = [text]
          config = process_top_level_presets(config) { |body| preamble << body }
          %w[files commands include exclude diffs].each do |key|
            next unless config.key?(key)
            unless config[key].is_a?(Array) && config[key].all? { |value| value.is_a?(String) && !value.strip.empty? }
              raise Ace::Bundle::Error, "Expected a list of strings in task bundle #{key}"
            end
          end
          @options = merge_params(config["params"]) if config["params"].is_a?(Hash)

          bundle = Models::BundleData.new(metadata: {source: path, frontmatter: frontmatter})
          process_base_content(bundle, config, @options)
          preamble << bundle.content unless bundle.content.empty?
          inputs = collect_template_inputs(config)
          bundle.source_files.concat(inputs[:files])
          bundle.files = inputs[:files].dup
          bundle.commands = inputs[:commands].dup
          process_pr_config(bundle, config, @options)

          if @section_processor.has_sections?({"bundle" => config})
            sections = @section_processor.process_sections({"bundle" => config}, @preset_manager) { |body| preamble << body }
            sections.each do |name, section|
              # Composition adds merged string keys after the local symbol keys.
              # Read the merged values, including files contributed by presets.
              section = section.transform_keys(&:to_sym)
              process_section_content(bundle, name, section, @options, config)
              bundle.source_files.concat(Array(section[:_processed_files]))
              bundle.add_section(name, section)
            end
          end

          errors = inputs[:errors] + Array(bundle.metadata[:errors])
          errors << bundle.metadata[:error] if bundle.metadata[:error]
          raise Ace::Bundle::Error, errors.join("; ") unless errors.empty?

          bundle.source_files.unshift({path: path, content: text})
          bundle.metadata = frontmatter.transform_keys(&:to_sym).merge(bundle.metadata)
          format = config["format"] || @options[:format] || "markdown-xml"
          render_task_inputs(bundle, inputs, path, preamble.join("\n\n"), format)
        end

        def render_task_inputs(bundle, inputs, path, source, format)
          formatter = Ace::Core::Molecules::OutputFormatter.new(format)
          if %w[json yaml xml].include?(format)
            # The legacy structured formats do not support mixed-type sections.
            # Flatten every processed record into one valid document.
            files = inputs[:files].dup
            diffs = Array(inputs[:diffs]).dup
            body = [source]
            bundle.sections.each_value do |section|
              files.concat(Array(section[:_processed_files]))
              diffs.concat(Array(section[:_processed_diffs]))
              body << section[:_processed_content] if section[:_processed_content]
            end
            if !diffs.empty? && format != "xml"
              # JSON and YAML omit the top-level diffs array.
              body << Ace::Core::Molecules::OutputFormatter.new("markdown").format(diffs: diffs)
            end
            files.unshift({path: path, content: body.join("\n\n")})
            bundle.content = formatter.format(files: files, commands: bundle.commands, diffs: diffs)
          else
            bundle.content = if inputs.values_at(:files, :commands, :diffs).compact.all?(&:empty?)
              source
            else
              formatter.format(inputs.merge(content: source))
            end
            bundle.content = Molecules::SectionFormatter.new(format).format_with_sections(bundle) if bundle.has_sections?
          end
          bundle.metadata[:rendered_format] = format
          bundle
        end

        def resolve_protocol(protocol_ref, protected_checked: false)
          if !protected_checked && protected_task_text(protocol_ref)
            raise Ace::Bundle::Error, "Captured protected task context must be consumed as text, never a reopened pathname"
          end
          require "ace/support/nav"
          engine = Ace::Support::Nav::Organisms::NavigationEngine.new
          protocol = protocol_ref.split("://", 2).first
          if engine.cmd_protocol?(protocol)
            raise Ace::Bundle::Error, "Command protocol sources are forbidden in review prompts" if @review_safe_mode

            path = engine.resolve_cmd_to_path(protocol_ref)
          else
            path = engine.resolve(protocol_ref)
          end

          if path && File.exist?(path)
            authorize_protocol_path!(protocol_ref, path)
            return path
          end

          if @options[:debug]
            if path.nil?
              warn "Warning: ace-nav could not resolve '#{protocol_ref}'"
            else
              warn "Warning: ace-nav path does not exist for '#{protocol_ref}': #{path}"
            end
          end
          nil
        end

        def protected_task_text(reference)
          return nil unless reference.is_a?(String) && reference.start_with?("task://")
          @protected_task_context ||= Molecules::ProtectedTaskContext.new
          @protected_task_context.load(reference, options: @options)
        end

        def resolve_file_reference(file_ref, protected_checked: false)
          # Check if it's a protocol reference (contains ://)
          if file_ref.match?(/^[\w-]+:\/\//)
            resolve_protocol(file_ref, protected_checked: protected_checked)
          elsif file_ref.start_with?("./") && @template_dir
            # Resolve ./ paths relative to the template file's directory
            File.join(@template_dir, file_ref)
          else
            # Regular file path or glob pattern (resolved from project root)
            file_ref
          end
        end

        def resolve_file_inputs(references)
          references.filter_map do |reference|
            if (text = protected_task_text(reference))
              {record: {path: reference, content: text}}
            elsif (path = resolve_file_reference(reference, protected_checked: true))
              {path: path}
            else
              yield reference if block_given?
              nil
            end
          end
        end

        def aggregate_file_inputs(inputs, missing, aggregator)
          paths = inputs.filter_map { |entry| entry[:path] } - missing
          unless inputs.any? { |entry| entry[:record] }
            return aggregate_paths(paths, aggregator)
          end
          # Retained protocol text enters the existing content record interface,
          # without a temporary pathname. Preserve mixed source order.
          inputs.each_with_object({files: [], errors: []}) do |entry, result|
            if entry[:record]
              result[:files] << entry.fetch(:record)
            elsif !missing.include?(entry.fetch(:path))
              part = aggregate_paths([entry.fetch(:path)], aggregator)
              result[:files].concat(part.fetch(:files))
              result[:errors].concat(part.fetch(:errors))
            end
          end
        end

        def aggregate_paths(paths, aggregator)
          if paths.any? { |path| path.include?("*") || path.include?("?") || path.include?("[") }
            aggregator.aggregate(paths)
          else
            aggregator.aggregate_files(paths)
          end
        end

        # Process content for a specific section
        def process_section_content(bundle, section_name, section_data, options, bundle_config = {})
          # Process all content types that are present in the section
          if has_files_content?(section_data)
            process_files_section(bundle, section_name, section_data, options, bundle_config)
          end

          if has_commands_content?(section_data)
            process_commands_section(bundle, section_name, section_data, options, bundle_config)
          end

          if has_diffs_content?(section_data)
            process_diffs_section(bundle, section_name, section_data, options)
          end

          if has_content_content?(section_data)
            process_inline_content_section(bundle, section_name, section_data, options)
          end
        end

        # Process files section content
        def process_files_section(bundle, section_name, section_data, options, bundle_config = {})
          files = section_data[:files] || section_data["files"] || []
          return unless files.any?

          # Resolve any protocol references (e.g., wfi://workflow-name)
          source_inputs = resolve_file_inputs(files) do |file_ref|
            if required_sources?
              bundle.metadata[:errors] ||= []
              bundle.metadata[:errors] << "Section '#{section_name}': unresolved file source: #{file_ref}"
            end
          end
          resolved_files = source_inputs.filter_map { |entry| entry[:path] }
          missing_sources = missing_required_sources(resolved_files, base_dir: options[:base_dir] || project_root,
            exclude: section_data[:exclude] || section_data["exclude"] || [])
          missing_sources.each do |pattern|
            bundle.metadata[:errors] ||= []
            bundle.metadata[:errors] << "Section '#{section_name}': unmatched required file pattern: #{pattern}"
          end

          aggregator = Ace::Core::Molecules::FileAggregator.new(
            max_size: options[:max_size] || options["max_size"],
            base_dir: options[:base_dir] || project_root,
            allowed_root: safe_allowed_root,
            allowed_paths: @allowed_protocol_files,
            exclude: section_data[:exclude] || section_data["exclude"] || []
          )

          result = aggregate_file_inputs(source_inputs, missing_sources, aggregator)

          # Store section files in section data
          section_data[:_processed_files] = result[:files]

          # Add files to bundle if embed_document_source is true
          if bundle_config["embed_document_source"]
            result[:files].each do |file_info|
              bundle.add_file(file_info[:path], file_info[:content])
            end
          end

          # Add errors if any
          result[:errors].each do |error|
            bundle.metadata[:errors] ||= []
            bundle.metadata[:errors] << "Section '#{section_name}': #{error}"
          end
        end

        def execute_bundle_command(command, timeout)
          result = @command_executor.execute(command, timeout: timeout, cwd: project_root)
          if @loading_task && (!result[:success] || result[:warning])
            reason = result[:error] || result[:warning] || "exit #{result[:exit_code]}"
            raise Ace::Bundle::Error, "Required command '#{command}' failed: #{reason}"
          end
          result
        end

        # Process commands section content
        def process_commands_section(bundle, section_name, section_data, options, bundle_config = {})
          commands = section_data[:commands] || section_data["commands"] || []
          return unless commands.any?

          reject_untrusted_commands!

          timeout = options[:timeout] || options["timeout"] || 30
          processed_commands = []

          commands.each do |command|
            cmd_result = execute_bundle_command(command, timeout)
            processed_commands << {
              command: command,
              output: cmd_result[:stdout],
              success: cmd_result[:success],
              error: cmd_result[:error]
            }
          end

          # Store processed commands in section data
          section_data[:_processed_commands] = processed_commands

          # Add commands to bundle (always, like in legacy processing)
          bundle.commands = (bundle.commands || []) + processed_commands
        end

        # Process top-level PR configuration
        # Delegates to PrBundleLoader for PR fetching and section integration
        # @return [Boolean] true if PR config was present (even if fetch failed), false otherwise
        def process_pr_config(bundle, bundle_config, options)
          pr_refs = bundle_config["pr"] || bundle_config[:pr]
          return false unless pr_refs
          reject_untrusted_diff_sources!

          PrBundleLoader.new(options).process(bundle, pr_refs)
        end

        # Process diffs section content
        def process_diffs_section(bundle, section_name, section_data, options)
          ranges = section_data[:ranges] || section_data["ranges"] || []
          return unless ranges.any?
          reject_untrusted_diff_sources!

          processed_diffs = []
          diff_paths = section_data[:paths] || section_data["paths"] || []

          ranges.each do |diff_range|
            result = generate_diff_safe(diff_range, paths: diff_paths)
            processed_diffs << result.slice(:range, :paths, :output, :success, :error)

            unless result[:success]
              bundle.metadata[:errors] ||= []
              error_prefix = (result[:error_type] == :git_error) ? "Git diff failed" : "Invalid diff range"
              bundle.metadata[:errors] << "Section '#{section_name}': #{error_prefix} for '#{diff_range}': #{result[:error]}"
            end
          end

          # Store processed diffs in section data
          section_data[:_processed_diffs] = processed_diffs
        end

        # Process inline content section
        def process_inline_content_section(bundle, section_name, section_data, options)
          content = section_data[:content] || section_data["content"]
          # Store content in section data
          section_data[:_processed_content] = content if content
        end

        # Process base content from context.base field
        #
        # Supports both file paths and inline content strings:
        # - File paths: Resolved via protocol or filesystem (e.g., "path/to/file.md", "wfi://context", "README")
        # - Inline content: Simple strings without path indicators (e.g., "System instructions")
        #
        # Resolution strategy prioritizes file existence to correctly handle extension-less files
        # (README, CONTEXT, etc.) while still supporting inline strings for simple use cases.
        def process_base_content(bundle, bundle_config, options)
          base_ref = bundle_config["base"] || bundle_config[:base]
          return unless base_ref && !base_ref.to_s.strip.empty?

          files_in_content = bundle.source_files.any? &&
            (!bundle_config["embed_document_source"] || @section_processor.has_sections?({"bundle" => bundle_config}))

          if (text = protected_task_text(base_ref))
            bundle.content = [text, (bundle.content if files_in_content)].compact.join("\n\n")
            bundle.metadata.merge!(base_ref: base_ref, base_type: "protected_prepared")
            bundle.source_files << {path: base_ref, content: text}
            return
          end

          # Check if base_ref looks like a file reference (has protocol, slashes, or is a known path pattern)
          # This heuristic helps prioritize file resolution for extension-less files
          has_protocol = base_ref.match?(/^[\w-]+:\/\//)
          has_path_separators = base_ref.match?(/[\/\\]/)
          looks_like_file_ref = has_protocol || has_path_separators ||
            (required_sources? && base_ref.match?(/\.(?:md|markdown|txt|json|ya?ml)\z/i))

          # Try to resolve as file reference first (handles extension-less files like README, CONTEXT)
          resolved_path = resolve_file_reference(base_ref, protected_checked: true)

          # Check if we successfully resolved to an existing file
          if resolved_path && File.exist?(resolved_path)
            # Load base content from file
            assert_allowed_file!(resolved_path)
            base_source = File.read(resolved_path)
            base_content = base_source.strip
            if base_content.empty?
              warn "Warning: Base file is empty: #{resolved_path}" if options[:debug]
            end

            # Store base content as primary content
            bundle.content = [base_content, (bundle.content if files_in_content)].compact.join("\n\n")
            bundle.metadata[:base_path] = resolved_path
            bundle.metadata[:base_ref] = base_ref
            bundle.metadata[:base_type] = "file"
            bundle.source_files << {path: resolved_path, content: base_source}
          elsif looks_like_file_ref
            # It looks like a file reference but resolution failed - set error
            if !resolved_path
              bundle.metadata[:base_error] = "Failed to resolve base reference: #{base_ref}"
              warn "Warning: Failed to resolve base reference: #{base_ref}" if options[:debug]
            else
              bundle.metadata[:base_error] = "Base file not found: #{resolved_path}"
              warn "Warning: Base file not found: #{resolved_path}" if options[:debug]
            end
            if required_sources?
              bundle.metadata[:errors] ||= []
              bundle.metadata[:errors] << bundle.metadata[:base_error]
            end
          else
            # Simple string without path indicators - treat as inline content
            # This allows direct definition of base context without requiring separate files
            # Example: base: "System instructions for the task"
            bundle.content = [base_ref.to_s.strip, (bundle.content if files_in_content)].compact.join("\n\n")
            bundle.metadata[:base_type] = "inline"
            bundle.metadata[:base_ref] = base_ref
          end
        end

        # Helper methods to detect content types in sections
        # Delegates to shared ContentChecker atom for consistency

        def has_files_content?(section_data)
          Atoms::ContentChecker.has_files_content?(section_data)
        end

        def has_commands_content?(section_data)
          Atoms::ContentChecker.has_commands_content?(section_data)
        end

        def has_diffs_content?(section_data)
          Atoms::ContentChecker.has_diffs_content?(section_data)
        end

        def has_content_content?(section_data)
          Atoms::ContentChecker.has_content_content?(section_data)
        end

        def project_root
          @project_root ||= Ace::Support::Fs::Molecules::ProjectRootFinder.find_or_current
        end

        # Generate diff with ace-git and return standardized result hash
        # Handles GitError and ArgumentError with standardized error handling
        # @param diff_range [String] Git range to diff
        # @param paths [Array<String>] Optional git path filters
        # @return [Hash] Result with :range, :output, :success, and optional :error
        def generate_diff_safe(diff_range, paths: [])
          normalized_paths = Array(paths).map(&:to_s).map(&:strip).reject(&:empty?).uniq
          diff_result = Ace::Git::Organisms::DiffOrchestrator.generate(ranges: [diff_range], paths: normalized_paths)
          {
            range: diff_range,
            paths: normalized_paths,
            output: diff_result.content,
            success: true
          }
        rescue Ace::Git::Error => e
          {
            range: diff_range,
            paths: Array(paths).map(&:to_s).map(&:strip).reject(&:empty?).uniq,
            output: "",
            success: false,
            error: e.message,
            error_type: :git_error
          }
        rescue ArgumentError => e
          {
            range: diff_range,
            paths: Array(paths).map(&:to_s).map(&:strip).reject(&:empty?).uniq,
            output: "",
            success: false,
            error: e.message,
            error_type: :invalid_range
          }
        end

        # Load plain markdown file with metadata-only frontmatter
        # Used as fallback for workflow files with description/allowed-tools but no context config
        # @param original_content [String] The full file content with frontmatter
        # @param frontmatter [Hash] Parsed frontmatter YAML
        # @param path [String] File path for source metadata
        # @return [Models::BundleData] Context with original content and metadata
        def load_plain_markdown(original_content, frontmatter, path)
          bundle = Models::BundleData.new
          # Use original_content (preserved before frontmatter stripping)
          bundle.content = original_content
          bundle.metadata[:raw_content_for_auto_format] = original_content
          # Store metadata from frontmatter using merge to preserve any existing metadata
          # Include frontmatter and frontmatter_yaml for parity with template path
          bundle.metadata = (bundle.metadata || {}).merge(
            frontmatter.transform_keys(&:to_sym)
          ).merge(
            source: path,
            frontmatter: frontmatter
          )
          # Store frontmatter_yaml if frontmatter was present
          bundle.metadata[:frontmatter_yaml] = frontmatter.to_yaml if frontmatter.any?

          # Check for frontmatter typos and store warnings in metadata
          warnings = detect_suspicious_keys(frontmatter, path)
          bundle.metadata[:warnings] = warnings if warnings.any?

          compress_bundle_sections(bundle)
          compress_rendered_bundle(bundle)
          bundle
        end

        # Delegate to Atoms::TypoDetector for architectural consistency
        # @deprecated Use Atoms::TypoDetector.detect_suspicious_keys directly
        def detect_suspicious_keys(frontmatter, path)
          return [] unless ENV["ACE_BUNDLE_STRICT"]

          Atoms::TypoDetector.detect_suspicious_keys(frontmatter, path)
        end

        def reject_untrusted_commands!
          return unless @review_safe_mode

          raise Ace::Bundle::Error, "Command sources are forbidden in review prompts"
        end

        def reject_untrusted_diff_sources!
          return unless @review_safe_mode

          raise Ace::Bundle::Error, "Secondary PR and Git diff sources are forbidden in review prompts"
        end

        def merge_params(params)
          if @review_safe_mode
            restricted = %w[allow_commands allowed_root allowed_paths base_dir]
            supplied = params.keys.map(&:to_s) & restricted
            unless supplied.empty?
              raise Ace::Bundle::Error, "Review template cannot override safety options: #{supplied.join(", ")}"
            end
          end
          @options.merge(params)
        end

        def required_sources?
          @review_safe_mode || @loading_task
        end

        def missing_required_sources(files, base_dir:, exclude:)
          return [] unless required_sources?

          files.select do |pattern|
            Ace::Core::Atoms::GlobExpander.expand_with_exclusions(pattern,
              base_dir: base_dir, exclude: exclude).empty?
          end
        end

        def record_review_preset_sources!(bundle, since:)
          return unless @review_safe_mode

          paths = @preset_manager.used_source_files.drop(since).uniq
          paths.each { |path| assert_allowed_file!(path) }
          bundle.metadata[:preset_source_files] = paths if paths.any?
          if paths.any?
            bundle.metadata[:preset_sources] = @preset_manager.used_source_snapshots.select { |source| paths.include?(source[:path]) }
          end
        end

        def record_review_template_source!(bundle, path, content)
          return bundle unless @review_safe_mode

          include_review_section_sources!(bundle)
          bundle.source_files << {path: path, content: content}
          bundle.source_files.uniq! { |file| [file[:path], file[:content]] }
          bundle
        end

        def include_review_section_sources!(bundle)
          return unless @review_safe_mode

          bundle.source_files += bundle.sections.values.flat_map { |section| Array(section[:_processed_files]) }
          bundle.source_files.uniq! { |file| [file[:path], file[:content]] }
        end

        def safe_allowed_root
          @review_allowed_root if @review_safe_mode
        end

        def assert_allowed_file!(path)
          return unless @review_safe_mode
          return unless File.exist?(path)

          root = File.realpath(safe_allowed_root)
          actual = File.realpath(path)
          return if actual == root || actual.start_with?("#{root}#{File::SEPARATOR}")
          return if @allowed_protocol_files.include?(actual)

          raise Ace::Bundle::Error, "File source outside allowed project root: #{path}"
        end

        def authorize_protocol_path!(reference, path)
          return unless @review_safe_mode

          actual = File.realpath(path)
          root = File.realpath(safe_allowed_root)
          return if actual == root || actual.start_with?("#{root}#{File::SEPARATOR}")

          unless reference.start_with?("prompt://")
            raise Ace::Bundle::Error, "Protocol file source outside allowed project root: #{reference}"
          end
          spec = Gem.loaded_specs["ace-review"] || Gem::Specification.find_by_name("ace-review")
          package_root = File.realpath(spec.full_gem_path)
          unless actual.start_with?("#{package_root}#{File::SEPARATOR}")
            raise Ace::Bundle::Error, "Prompt source is not owned by the installed ace-review package: #{reference}"
          end

          @allowed_protocol_files << actual unless @allowed_protocol_files.include?(actual)
        rescue Gem::LoadError
          raise Ace::Bundle::Error, "Cannot validate installed ace-review prompt source: #{reference}"
        end

        # Delegate to Atoms::TypoDetector for architectural consistency
        # @deprecated Use Atoms::TypoDetector.typo_distance directly
        def typo_distance(str1, str2)
          Atoms::TypoDetector.typo_distance(str1, str2)
        end
      end
    end
  end
end
