# frozen_string_literal: true

require_relative "../test_helper"
require "ace/test_runner/organisms/test_orchestrator"
require "ace/support/cli/toolchain"
require "minitest/mock"
require "open3"
require "rbconfig"
require "tmpdir"
require "fileutils"
require "json"

class ExplicitFileExecutionTest < Minitest::Test
  # The commissioned 0.28.2 defect fix wires the subprocess command builder to
  # the selected toolchain: installed-mode children run the interpreter
  # directly against the fixture-restored runtime surface (a release bundle
  # binstub would hijack BUNDLE_GEMFILE), development mode keeps the bundler
  # bootstrap for the locked dependency set. A regression here silently
  # reintroduces the bundler-activation startup failure.
  #
  # The wiring is exercised in a fresh child process: on an installed runtime
  # in direct mode the published runner's orchestrator definition is live
  # (Ruby feature matching) and has no candidate methods, while loading this
  # checkout's orchestrator closure mid-process would re-define shared
  # collaborators for the rest of the batch. A child that loads ONLY this
  # checkout's orchestrator observes the real wiring decision on any
  # toolchain.
  def test_subprocess_command_builder_bootstrap_tracks_the_selected_toolchain
    observed_path = File.join(Dir.mktmpdir("t286-wiring"), "wiring.json")
    child_env = {
      "PATH" => ENV["PATH"],
      "HOME" => Dir.tmpdir,
      "GEM_HOME" => Gem.dir,
      "GEM_PATH" => Gem.path.join(File::PATH_SEPARATOR)
    }

    # A source bundle exposes path gems via Bundler rather than the plain GEM
    # surface. Supply their library directories explicitly in the fixture.
    load_paths = unless Ace::Support::Cli::Toolchain.installed?
      Gem.loaded_specs.values.filter_map do |spec|
        spec.full_require_paths if spec.name.start_with?("ace-")
      end.flatten
    end
    library_args = Array(load_paths).uniq.flat_map { |path| ["-I", path] }
    _stdout, stderr, status = Open3.capture3(
      child_env, RbConfig.ruby, *library_args, "-e", wiring_probe_script(observed_path),
      chdir: Dir.tmpdir, unsetenv_others: true
    )
    assert status.success?, "wiring probe child failed:\n#{stderr}"

    wiring = JSON.parse(File.read(observed_path))
    assert_equal false, wiring.fetch("installed"),
      "installed-mode children must not wrap the interpreter in bundler"
    assert_equal true, wiring.fetch("development"),
      "development mode must keep the bundler bootstrap"
  ensure
    FileUtils.rm_rf(File.dirname(observed_path)) if defined?(observed_path) && observed_path
  end

  def test_public_line_selection_and_atomic_refusal_in_both_modes
    Dir.mktmpdir("public-selection") do |directory|
      test_directory = File.join(directory, "test/fast")
      FileUtils.mkdir_p(test_directory)
      File.write(File.join(directory, "Gemfile"), "eval_gemfile #{File.join(File.expand_path('../../..', __dir__), 'Gemfile').inspect}\n")
      configure_fixture_bundle(directory)
      file = File.join(test_directory, "selected_test.rb")
      marker = File.join(directory, "executed")
      loaded = File.join(directory, "loaded")
      File.write(file, <<~SOURCE)
        require "minitest/autorun"
        File.write(#{loaded.inspect}, "loaded")
        class PublicSelectedFixture < Minitest::Test
          def test_one; File.open(#{marker.inspect}, "a") { |io| io.puts("one") }; assert true; end
          def test_one_more; File.open(#{marker.inspect}, "a") { |io| io.puts("other") }; end
        end
      SOURCE
      executable = File.expand_path("../../../bin/ace-test", __dir__)
      %w[--direct --subprocess].each do |mode|
        output, error, status = Open3.capture3(RbConfig.ruby, executable, "--package", directory, mode, "#{file}:4", "#{file}:4", "--no-save")
        assert status.success?, "#{mode}: #{output}\n#{error}"
        assert_equal ["one"], File.readlines(marker, chomp: true)
        File.unlink(marker)
        File.unlink(loaded)
        other = File.join(test_directory, "duplicate_test.rb")
        File.write(other, File.read(file))
        [["#{file}:4", "#{other}:4"], ["#{file}:4", "#{file}:2"], [file, "#{file}:4"], ["#{file}:0"]].each do |selectors|
          output, error, status = Open3.capture3(RbConfig.ruby, executable, "--package", directory, mode, *selectors, "--no-save")
          refute status.success?, "#{mode}: #{output}\n#{error}"
          refute File.exist?(marker)
          refute File.exist?(loaded)
        end
      end
    end
  end

  def test_orchestrator_bypasses_targets_when_explicit_files_provided
    # Create configuration with both targets and explicit files
    options = {
      files: ["test/fast/atoms/test_detector_test.rb"],
      config_path: nil
    }

    orchestrator = Ace::TestRunner::Organisms::TestOrchestrator.new(options)

    # The orchestrator should NOT execute sequentially when explicit files are provided
    refute orchestrator.send(:should_execute_sequentially?),
      "Expected should_execute_sequentially? to return false when explicit files are provided"
  end

  def test_orchestrator_uses_targets_when_no_files_provided
    # Create configuration with targets but no explicit files
    options = {
      files: nil,
      target: "smoke",
      config_path: nil
    }

    orchestrator = Ace::TestRunner::Organisms::TestOrchestrator.new(options)
    configuration = orchestrator.configuration

    # Manually set execution mode and targets to simulate by-target execution
    configuration.instance_variable_set(:@execution, {mode: "by-target"})
    configuration.instance_variable_set(:@targets, {"smoke" => ["test/fast/atoms/test_detector_test.rb"]})

    # Should execute sequentially when no files but targets and target are configured
    assert orchestrator.send(:should_execute_sequentially?),
      "Expected should_execute_sequentially? to return true when targets and target are configured without explicit files"
  end

  def test_orchestrator_handles_empty_files_array
    # Create configuration with empty files array
    options = {
      files: [],
      config_path: nil
    }

    orchestrator = Ace::TestRunner::Organisms::TestOrchestrator.new(options)

    # Empty array should NOT bypass target resolution (!@configuration.files.empty? evaluates to false)
    # When config has by-target mode with "all" target, should return true
    # (empty array doesn't trigger the explicit files bypass on line 268)
    result = orchestrator.send(:should_execute_sequentially?)

    # Result depends on whether config has by-target mode + targets defined
    # In the project's config, mode is "by-target" and "all" target exists
    assert result,
      "Expected should_execute_sequentially? to return true for empty files array when by-target mode is configured"
  end

  def test_orchestrator_handles_multiple_explicit_files
    # Create configuration with multiple explicit files
    options = {
      files: [
        "test/fast/atoms/test_detector_test.rb",
        "test/models/test_configuration_test.rb"
      ],
      config_path: nil
    }

    orchestrator = Ace::TestRunner::Organisms::TestOrchestrator.new(options)

    # Should bypass targets when multiple files are provided
    refute orchestrator.send(:should_execute_sequentially?),
      "Expected should_execute_sequentially? to return false when multiple explicit files are provided"
  end

  def test_orchestrator_handles_file_with_line_number
    # Create configuration with file:line format
    options = {
      files: ["test/fast/atoms/test_detector_test.rb:42"],
      config_path: nil
    }

    orchestrator = Ace::TestRunner::Organisms::TestOrchestrator.new(options)

    # Should bypass targets even with line number notation
    refute orchestrator.send(:should_execute_sequentially?),
      "Expected should_execute_sequentially? to return false when file with line number is provided"
  end

  def test_configuration_preserves_explicit_files
    # Verify that explicit files are preserved in configuration
    options = {
      files: ["test/fast/atoms/test_detector_test.rb"],
      config_path: nil
    }

    orchestrator = Ace::TestRunner::Organisms::TestOrchestrator.new(options)
    configuration = orchestrator.configuration

    assert_equal ["test/fast/atoms/test_detector_test.rb"], configuration.files,
      "Expected configuration to preserve explicit files"
  end

  def test_find_test_files_returns_explicit_files
    # Verify that find_test_files returns only the explicit files
    options = {
      files: ["test/fast/atoms/test_detector_test.rb"],
      config_path: nil
    }

    orchestrator = Ace::TestRunner::Organisms::TestOrchestrator.new(options)

    # Call find_test_files (private method)
    files = orchestrator.send(:find_test_files)

    assert_equal ["test/fast/atoms/test_detector_test.rb"], files,
      "Expected find_test_files to return only the explicit files"
  end

  def test_explicit_file_cannot_override_a_target
    options = {
      files: ["test/fast/atoms/test_detector_test.rb"],
      target: "smoke",
      config_path: nil
    }

    orchestrator = Ace::TestRunner::Organisms::TestOrchestrator.new(options)

    # Should bypass targets because explicit files are provided
    refute orchestrator.send(:should_execute_sequentially?),
      "Expected should_execute_sequentially? to return false when both files and target are provided"

    error = assert_raises(Ace::TestRunner::Error) { orchestrator.send(:find_test_files) }
    assert_match(/outside target "smoke"/, error.message)
  end

  private

  # Runs in a fresh child that loads ONLY this checkout's orchestrator (no
  # published runner loaded, so the checkout definitions are the live ones)
  # and reports the command-builder bundler decision per toolchain mode.
  def wiring_probe_script(observed_path)
    checkout_root = File.expand_path("../..", __dir__)
    <<~RUBY
      require "json"
      require "minitest/mock"
      require "ace/support/cli/toolchain"
      $LOAD_PATH.unshift(#{File.join(checkout_root, "lib").inspect})
      require "ace/test_runner/organisms/test_orchestrator"

      wiring = {}
      Ace::Support::Cli::Toolchain.stub(:installed?, true) do
        wiring["installed"] = Ace::TestRunner::Organisms::TestOrchestrator.allocate
          .send(:test_command_builder).instance_variable_get(:@bundler)
      end
      Ace::Support::Cli::Toolchain.stub(:installed?, false) do
        wiring["development"] = Ace::TestRunner::Organisms::TestOrchestrator.allocate
          .send(:test_command_builder).instance_variable_get(:@bundler)
      end
      File.write(#{observed_path.inspect}, JSON.generate(wiring))
    RUBY
  end
end
