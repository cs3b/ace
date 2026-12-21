# frozen_string_literal: true

# Resolve monorepo dependencies from workspace sources, not installed gems
# (installed ace-support-* may lag the in-repo versions).
%w[ace-support-cli ace-support-config ace-support-core].each do |pkg|
  lib = File.expand_path("../../#{pkg}/lib", __dir__)
  $LOAD_PATH.unshift(lib) if Dir.exist?(lib)
end

require "ace/lab"
require "ace/support/cli"

require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "yaml"
require "json"

module LabTestHelper
  # Shared passwd-entry stub for account_lookup seams (uid/gid/dir as
  # needed by the provisioners and verifiers; shell for the readiness
  # verifier's login-class check — nil means "unknown", which passes).
  FakeEntry = Struct.new(:name, :uid, :gid, :dir, :shell, keyword_init: true)

  # Builds a real gem and installs it --local into a real GEM_HOME under
  # dir (dir/runtime), offline, so gem-set tests parse REAL rubygems
  # output. The install strips the invoking process's bundler context
  # (nil unsets in spawn env) so the gem lands in the tmpdir runtime,
  # never the bundle, and names the install dir explicitly: a RubyGems
  # whose operating-system defaults make `gem install` a --user-install
  # (Debian) would otherwise ignore GEM_HOME and land the gem in the
  # invoking user's gem directory. Returns the gem_home path; skips when
  # the gem toolchain is unavailable.
  #
  # The runtime also carries the bundle tooling the interpreter ships
  # none with (see non_default_gem): the real-bundle paths converge through
  # the `bundle` executable the runtime's own GEM_HOME/GEM_PATH resolve, and
  # Bundler's binstub generation needs erb.
  # dependencies: {"name" => "requirement"} runtime dependencies baked
  # into the fixture gem; ignore_dependencies installs with RubyGems'
  # --ignore-dependencies so a closure gap can be staged offline.
  def build_and_install_gem(dir, name, version, dependencies: {}, ignore_dependencies: false, files: {})
    dependency_lines = dependencies.map do |dep_name, requirement|
      "        s.add_dependency #{dep_name.inspect}, #{requirement.inspect}"
    end.join("\n")
    files.each do |relative, content|
      file = File.join(dir, relative)
      FileUtils.mkdir_p(File.dirname(file))
      File.write(file, content)
      File.chmod(0o640, file)
    end
    gemspec = File.join(dir, "#{name}.gemspec")
    File.write(gemspec, <<~SPEC)
      Gem::Specification.new do |s|
        s.name = #{name.inspect}
        s.version = #{version.inspect}
        s.summary = "lab test fixture"
        s.authors = ["ace-lab tests"]
        s.files = #{files.keys.inspect}
        s.bindir = "exe"
        s.executables = #{files.keys.grep(%r{\Aexe/}).map { |path| File.basename(path) }.inspect}
#{dependency_lines}
      end
    SPEC
    built = system("gem", "build", gemspec, chdir: dir, out: File::NULL, err: File::NULL)
    gem_file = File.join(dir, "#{name}-#{version}.gem")
    skip "gem build unavailable" unless built && File.file?(gem_file)

    gem_home = File.join(dir, "runtime", RUBY_ENGINE, RbConfig::CONFIG.fetch("ruby_version"))
    FileUtils.mkdir_p(gem_home)
    install_argv = ["gem", "install", "--local", gem_file, "--no-document"]
    install_argv << "--ignore-dependencies" if ignore_dependencies
    installed = install_gem_into(gem_home, *install_argv)
    skip "gem install unavailable" unless installed
    BUNDLE_TOOLING.each do |tool|
      spec = non_default_gem(tool)
      install_bundle_tooling(gem_home, spec) if spec
    end

    gem_home
  end

  # Gems the real-bundle paths need resolvable from the runtime alone.
  BUNDLE_TOOLING = %w[bundler erb].freeze

  # The installed specification of a gem the interpreter does NOT ship as a
  # default gem, or nil. Bundler is not a locked dependency of a lab runtime:
  # the gemset provisioner converges it with the `bundle` executable the
  # runtime's Ruby resolves (and Bundler's binstub generation needs erb), so
  # where the interpreter ships none, the fixture names the libraries the
  # test process runs on — never a parent gem home.
  def non_default_gem(name)
    spec = Gem::Specification.find_by_name(name)
    spec.default_gem? ? nil : spec
  rescue Gem::MissingSpecError
    nil
  end

  # The lib directories a child started without the parent's gem selectors
  # needs on RUBYLIB to `require` the bundle tooling (a generated binstub
  # does `require "bundler/setup"`): empty where the interpreter ships
  # them as default gems.
  def bundle_tooling_libs
    BUNDLE_TOOLING.filter_map do |tool|
      spec = non_default_gem(tool)
      File.join(spec.full_gem_path, "lib") if spec
    end
  end

  # Installs an installed gem into the fixture runtime --local, from the
  # archive RubyGems kept in its cache when it installed the gem.
  def install_bundle_tooling(gem_home, spec)
    archive = File.join(spec.base_dir, "cache", "#{spec.full_name}.gem")
    return unless File.file?(archive)

    installed = install_gem_into(gem_home, "gem", "install", "--local", archive, "--no-document",
      "--ignore-dependencies")
    skip "gem install #{spec.full_name} unavailable" unless installed
  end

  # Runs a `gem install` into gem_home under the hermetic install
  # environment: the invoking process's bundler/Ruby injection and gem
  # selectors unset, the runtime pinned, and --no-user-install explicit so
  # the target is GEM_HOME even where the RubyGems operating-system
  # defaults say otherwise.
  def install_gem_into(gem_home, *argv)
    system({"GEM_HOME" => gem_home, "GEM_PATH" => gem_home,
      "RUBYOPT" => nil, "RUBYLIB" => nil, "BUNDLER_SETUP" => nil,
      "BUNDLE_BIN_PATH" => nil, "BUNDLE_GEMFILE" => nil,
      "BUNDLER_VERSION" => nil, "BUNDLE_BUNDLER_VERSION" => nil},
      *argv, "--no-user-install", out: File::NULL, err: File::NULL)
  end

  def with_local_gem_source(gem_home)
    require "rubygems/package"
    require "zlib"
    Dir.mktmpdir do |repository|
      FileUtils.mkdir_p(File.join(repository, "gems"))
      FileUtils.cp(Dir.glob(File.join(gem_home, "cache", "*.gem")), File.join(repository, "gems"))
      specs = Dir.glob(File.join(repository, "gems", "*.gem")).map { |path| Gem::Package.new(path).spec }
      quick = File.join(repository, "quick", "Marshal.4.8")
      FileUtils.mkdir_p(quick)
      specs.each do |spec|
        File.binwrite(File.join(quick, "#{spec.full_name}.gemspec.rz"), Zlib::Deflate.deflate(Marshal.dump(spec)))
      end
      %w[specs latest_specs prerelease_specs].each do |name|
        rows = specs.select { |spec| name == "prerelease_specs" ? spec.version.prerelease? : !spec.version.prerelease? }
          .map { |spec| [spec.name, spec.version, spec.platform] }.sort_by(&:first)
        Zlib::GzipWriter.open(File.join(repository, "#{name}.4.8.gz")) { |file| file.write(Marshal.dump(rows)) }
      end
      Gem.stub(:sources, Gem::SourceList.from(["file://#{repository}"])) { yield }
    end
  end

  # Rekey authorization principals to the verified local process identity so
  # services built through TopologyService.from_config authorize this process
  def authorized_for_local(config, projects = nil)
    projects ||= config["topology"]["projects"].map { |p| p["id"] }
    config["authorization"]["principals"] = {
      Ace::Lab::Molecules::CallerAuthorizer.local_identity.first => {"projects" => projects}
    }
    config
  end

  # Valid multi-project topology used as a base by query-level tests. Tests
  # deep-modify a dup of this hash; never mutate it in place.
  def topology_config
    {
      "schema_version" => 1,
      "authorization" => {
        "principals" => {
          "operator" => {"projects" => %w[atlas borealis]}
        }
      },
      "topology" => {
        "projects" => [
          {"id" => "atlas", "label" => "Atlas platform"},
          {"id" => "borealis"}
        ],
        "agents" => [
          {
            "id" => "atlas-planner", "project" => "atlas", "role" => "planner",
            "capabilities" => ["planning"],
            "binding" => {"kind" => "runtime", "state" => "active",
                          "instance_id" => "inst-planner-1", "attested_instance_id" => "inst-planner-1"}
          },
          {
            "id" => "atlas-coder", "project" => "atlas", "role" => "coder",
            "capabilities" => %w[coding planning],
            "binding" => {"kind" => "runtime", "state" => "active",
                          "instance_id" => "inst-coder-1", "attested_instance_id" => "inst-coder-9"}
          }
        ],
        "services" => [
          {
            "id" => "atlas-search", "project" => "atlas",
            "capabilities" => ["search"], "default_for" => ["search"],
            "endpoint" => {"kind" => "http", "url" => "https://search.example.internal:8443/q?token=secret#frag"},
            "binding" => {"kind" => "service", "state" => "active",
                          "instance_id" => "inst-search-1", "attested_instance_id" => "inst-search-1"}
          },
          {
            "id" => "atlas-index", "project" => "atlas",
            "capabilities" => ["search", "index"],
            "endpoint" => {"kind" => "http", "url" => "https://index.example.internal/q?token=secret2"},
            "binding" => {"kind" => "service", "state" => "active",
                          "instance_id" => "inst-index-1", "attested_instance_id" => "inst-index-1"}
          },
          {
            "id" => "borealis-search", "project" => "borealis",
            "capabilities" => ["search"],
            "endpoint" => {"kind" => "http", "url" => "https://b-search.example.internal"},
            "binding" => {"kind" => "service", "state" => "active",
                          "instance_id" => "inst-bsearch-1", "attested_instance_id" => "inst-bsearch-1"}
          }
        ]
      }
    }
  end
end

class Minitest::Test
  include LabTestHelper
end
