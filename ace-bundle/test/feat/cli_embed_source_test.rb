# frozen_string_literal: true

require_relative "../test_helper"
require "fileutils"
require "tmpdir"

# Tests for embed-source functionality
# Optimized to use API calls instead of subprocess for fast execution (~50ms vs ~2.5s)
# See PR #114 for performance optimization details
class CLIEmbedSourceTest < AceTestCase
  def setup
    # Create a temporary directory for test files
    @test_dir = Dir.mktmpdir
    @original_pwd = Dir.pwd
    Dir.chdir(@test_dir)

    create_test_files
  end

  def teardown
    Dir.chdir(@original_pwd)
    FileUtils.rm_rf(@test_dir) if @test_dir && File.exist?(@test_dir)
  end

  def create_test_files
    # Create a sample file to reference (use absolute path for reliability)
    @sample_path = File.join(@test_dir, "sample.md")
    File.write(@sample_path, "Sample file content")

    # Create prompt file WITHOUT embed_document_source in frontmatter
    @prompt_path = File.join(@test_dir, "prompt.md")
    File.write(
      @prompt_path,
      <<~MARKDOWN
        ---
        bundle:
          files:
            - #{@sample_path}
        ---
        This is the prompt content
      MARKDOWN
    )

    # Create prompt file WITH embed_document_source: false in frontmatter
    @prompt_no_embed_path = File.join(@test_dir, "prompt-no-embed.md")
    File.write(
      @prompt_no_embed_path,
      <<~MARKDOWN
        ---
        bundle:
          embed_document_source: false
          files:
            - #{@sample_path}
        ---
        This is the prompt content with embed disabled
      MARKDOWN
    )
  end

  # Helper: Load context file via API (equivalent to CLI `ace-bundle <file> [-e]`)
  # Tests CLI behavior without subprocess overhead by calling the same API the CLI uses
  # @param file_path [String] Path to context file with YAML frontmatter
  # @param embed_source [Boolean] Equivalent to CLI `-e`/`--embed-source` flag
  # @return [String] The generated context content
  def load_context(file_path, embed_source: false)
    result = Ace::Bundle.load_file(file_path, embed_source: embed_source)
    refute result.metadata[:error], "API should not have errors: #{result.metadata[:error]}"
    result.content
  end

  def load_task(spec, loader: Ace::Bundle::Organisms::BundleLoader.new)
    path = File.join(@test_dir, "task.s.md")
    File.write(path, spec)
    loader.stub(:resolve_protocol, path) { loader.load_auto("task://083") }
  end

  def test_task_always_embeds_spec_even_with_base_and_explicit_no_embed
    spec = <<~SPEC
      ---
      id: 8pp.t.083
      bundle:
        embed_document_source: false
        base: Context before the inputs
        files: [./sample.md]
      ---

      # Task body
    SPEC
    loader = Ace::Bundle::Organisms::BundleLoader.new(compressor: "off")
    result = load_task(spec, loader: loader)
    assert_nil result.metadata[:error]
    assert_includes result.content, spec
    assert_includes result.content, "Context before the inputs\n\n<files>"
    assert_equal 1, result.content.scan("Sample file content").length
    refute_includes loader.load_file(@prompt_no_embed_path).content, "prompt content with embed disabled"
  end

  def test_task_requires_body_and_named_sources_without_partial_output
    [
      ["---\nid: 8pp.t.083\n---\n", "body"],
      ["---\nbundle: [{}]\n---\n# Task", "bundle"],
      ["---\nbundle: [\n---\n# Task", "line"],
      ["---\nbundle:\n  files: [missing.md]\n---\n# Task", "missing.md"],
      ["---\nbundle:\n  files: [missing/*.txt]\n---\n# Task", "missing/*.txt"],
      ["---\nbundle:\n  include: [other/*.txt]\n---\n# Task", "other/*.txt"],
      ["---\nbundle:\n  base: absent.md\n---\n# Task", "absent.md"],
      ["---\nbundle:\n  presets: [unknown-preset]\n---\n# Task", "unknown-preset"]
    ].each do |spec, expected|
      result = load_task(spec)
      assert_includes result.metadata[:error], expected
      assert_empty result.content
    end
  end

  def test_failed_or_truncated_task_commands_are_required_in_top_level_and_sections
    ["commands: [failed-check]", "sections: {checks: {commands: [failed-check]}}"].each do |config|
      [{success: false, exit_code: 3}, {success: true, warning: "Output truncated"}].each do |status|
        Ace::Core::Atoms::CommandExecutor.stub(:execute, status) do
          result = load_task("---\nbundle:\n  #{config}\n---\n# Task")
          assert_includes result.metadata[:error], "failed-check"
          assert_empty result.content
        end
      end
    end
  end

  def test_task_section_combines_its_own_files_and_the_referenced_preset
    FileUtils.mkdir_p(".ace/bundle/presets")
    File.write(".ace/bundle/presets/detail.md", "---\nbundle:\n  files: [extra.md]\n---\nPreset notes")
    File.write("extra.md", "Additional source")
    spec = <<~SPEC
      ---
      bundle:
        sections:
          evidence:
            presets: [detail]
            files: [sample.md]
      ---
      # Use the evidence
    SPEC
    result = load_task(spec)
    assert_nil result.metadata[:error]
    assert_includes result.content, "Sample file content"
    assert_includes result.content, "Additional source"
    assert_includes result.content, "Preset notes"
    File.unlink("extra.md")
    assert_includes load_task(spec).metadata[:error], "extra.md"
  end

  def test_task_normalizes_each_preset_before_merging_sources
    FileUtils.mkdir_p(".ace/bundle/presets")
    File.write(".ace/bundle/presets/detail.md", "---\nbundle:\n  sources: [{file: extra.md}]\n---\nDetail")
    File.write(".ace/bundle/presets/outer.md", "---\nbundle:\n  sources: [{preset: detail}, sample.md]\n---\nOuter")
    File.write("extra.md", "Additional source")
    spec = "---\nbundle:\n  presets: [outer]\n---\n# Source"
    result = load_task(spec)
    assert_nil result.metadata[:error]
    assert_includes result.content, "Sample file content"
    assert_includes result.content, "Additional source"
    File.unlink("extra.md")
    assert_includes load_task(spec).metadata[:error], "extra.md"
    invalid = load_task("---\nbundle:\n  sources: [{path: ignored.md}]\n---\n# Source")
    assert_includes invalid.metadata[:error], "sources[0]"
  end

  def test_structured_task_output_preserves_mixed_section_inputs
    require "rexml/document"
    spec = <<~SPEC
      ---
      id: 8pp.t.083
      bundle:
        sections:
          evidence:
            files: [./sample.md]
            commands: [check-source]
            content: Section instructions
      ---
      # Use the evidence
    SPEC
    %w[json yaml xml].each do |format|
      loader = Ace::Bundle::Organisms::BundleLoader.new(format: format)
      Ace::Core::Atoms::CommandExecutor.stub(:execute, {success: true, stdout: "Verified evidence"}) do
        result = load_task(spec, loader: loader)
        assert_nil result.metadata[:error]
        if format == "xml"
          doc = REXML::Document.new(result.content)
          files = doc.get_elements("/context/files/file/content").map(&:text)
          output = doc.elements["/context/commands/command/output"].text
        else
          doc = (format == "json") ? JSON.parse(result.content) : YAML.safe_load(result.content)
          files = doc.fetch("files").map { |file| file.fetch("content") }
          output = doc.fetch("commands").first.fetch("output")
        end
        assert_includes files.join, spec
        assert_includes files.join, "Section instructions"
        assert_includes files, "Sample file content"
        assert_equal "Verified evidence", output
      end
    end
  end

  def test_task_accepts_the_same_timestamp_as_the_task_parser
    spec = "---\nid: 8pp.t.083\ncreated_at: 2026-10-12 12:34:56\n---\n# Source\n"
    assert_equal spec, load_task(spec).content
  end

  def test_short_flag_enables_embedding
    # -e flag is equivalent to embed_source: true option
    output = load_context(@prompt_path, embed_source: true)

    assert_match(/This is the prompt content/, output, "Should embed source content")
    assert_match(/Sample file content/, output, "Should embed referenced files")
  end

  def test_long_flag_enables_embedding
    # --embed-source flag is equivalent to embed_source: true option
    output = load_context(@prompt_path, embed_source: true)

    assert_match(/This is the prompt content/, output, "Should embed source content")
    assert_match(/Sample file content/, output, "Should embed referenced files")
  end

  def test_flag_overrides_frontmatter_false
    output = load_context(@prompt_no_embed_path, embed_source: true)

    # CLI flag should override frontmatter setting
    assert_match(/This is the prompt content with embed disabled/, output,
      "Should embed source content despite frontmatter saying false")
    assert_match(/Sample file content/, output, "Should embed referenced files")
  end

  def test_no_flag_respects_frontmatter_false
    output = load_context(@prompt_no_embed_path, embed_source: false)

    # Should NOT embed source when frontmatter says false and no CLI flag
    refute_match(/This is the prompt content with embed disabled/, output,
      "Should not embed source content when disabled in frontmatter")
    # Files should still be included in formatted output
    assert_match(/Sample file content/, output,
      "Should still show file content in formatted output")
  end

  def test_flag_works_with_output_mode
    # Output mode is a write concern, not a load concern
    # The embed_source option works regardless of output mode
    output = load_context(@prompt_path, embed_source: true)

    assert_match(/This is the prompt content/, output,
      "Should embed source content with --output stdio")
  end

  def test_flag_works_with_minimal_frontmatter
    # Create a file with minimal frontmatter (no embed_document_source setting)
    minimal_path = File.join(@test_dir, "minimal.md")
    File.write(
      minimal_path,
      <<~MARKDOWN
        ---
        bundle:
          files:
            - #{@sample_path}
        ---
        This is content with minimal frontmatter
      MARKDOWN
    )

    # Should not crash with NoMethodError on nil config
    output = load_context(minimal_path, embed_source: true)

    assert_match(/This is content with minimal frontmatter/, output,
      "Should embed source content when flag is used")
    assert_match(/Sample file content/, output,
      "Should also include referenced files")
  end
end
