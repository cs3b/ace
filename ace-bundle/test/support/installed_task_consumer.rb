# frozen_string_literal: true

require "fileutils"
require "open3"
require "rubygems/installer"
require "rubygems/package"
require "timeout"
require "ace/core/atoms/process_terminator"

# Install the actual runtime closure outside Bundler, without a network or host GEM_PATH.
class InstalledTaskConsumer
  attr_reader :project, :gems

  def initialize(root, source: File.expand_path("../../..", __dir__))
    @source = source
    @root = File.realpath(root)
    @project = File.join(@root, "project")
    @gems = File.join(@root, "gems")
    @installed = {}
    %w[home project tmp artifacts].each { |dir| FileUtils.mkdir_p(File.join(@root, dir)) }
    %w[ace-bundle ace-task].each { |name| install(name) }
  end

  def run(command, *args, env: {}, cwd: project)
    clean = {
      "HOME" => File.join(@root, "home"), "TMPDIR" => File.join(@root, "tmp"),
      "GEM_HOME" => gems, "GEM_PATH" => gems, "GEM_SPEC_CACHE" => File.join(@root, "spec-cache"),
      "ACE_TOOLCHAIN" => "installed", "PATH" => "#{File.dirname(RbConfig.ruby)}:/usr/bin:/bin",
      "LANG" => "en_US.UTF-8"
    }
    Open3.popen2e(clean.merge(env), File.join(gems, "bin", command), *args,
      chdir: cwd, unsetenv_others: true, pgroup: true) do |stdin, output, waiter|
      stdin.close
      Timeout.timeout(30) { [output.read, waiter.value] }
    rescue Timeout::Error
      Ace::Core::Atoms::ProcessTerminator.terminate(-waiter.pid)
      raise
    end
  end

  def installed_path(name)
    File.join(gems, "gems", @installed.fetch(name).full_name)
  end

  private

  def install(name, requirement = Gem::Requirement.default)
    if (installed = @installed[name])
      raise "dependency mismatch: #{name}" unless requirement.satisfied_by?(installed.version)
      return
    end

    source = File.join(@source, name)
    spec = if name.start_with?("ace-")
      Dir.chdir(source) { Gem::Specification.load(File.join(source, "#{name}.gemspec")) }
    else
      Gem::Specification.find_by_name(name, requirement)
    end
    raise "missing or mismatched dependency: #{name}" unless spec && requirement.satisfied_by?(spec.version)
    @installed[name] = spec
    spec.runtime_dependencies.each { |dep| install(dep.name, dep.requirement) }
    if name.start_with?("ace-")
      artifact = File.join(@root, "artifacts", "#{spec.full_name}.gem")
      Dir.chdir(source) { Gem::Package.build(spec, true, false, artifact) }
      Gem::Installer.at(artifact, install_dir: gems, wrappers: true, document: []).install
    elsif !spec.default_gem?
      # Reuse the locked external dependencies and their compiled native extensions.
      FileUtils.mkdir_p(File.join(gems, "gems"))
      FileUtils.cp_r(spec.full_gem_path, installed_path(name))
      FileUtils.mkdir_p(File.join(gems, "specifications"))
      File.write(File.join(gems, "specifications", "#{spec.full_name}.gemspec"), spec.to_ruby)
      if File.directory?(spec.extension_dir)
        destination = File.join(gems, "extensions", Gem::Platform.local.to_s, Gem.extension_api_version, spec.full_name)
        FileUtils.mkdir_p(File.dirname(destination))
        FileUtils.cp_r(spec.extension_dir, destination)
      end
    end
  end
end
