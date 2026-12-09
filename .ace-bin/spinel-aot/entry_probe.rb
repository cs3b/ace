# frozen_string_literal: true

# Compiled probe for the support gems. Neither CLI of this pilot arrives at
# some of the code the ladder restores -- FileConfigResolver's path rules,
# Config#get and #merge, PathExpander's environment variables, the probe
# progress reporter -- so the two matrices cannot tell a restoration that
# works from one that is mis-compiled. This program calls those places
# directly: run under CRuby and compiled, its output must be identical
# (probe.sh does both runs). Every line prints plain data, never an object
# with an address, and paths relative to the repository root.

if defined?(SPINEL)
  require_relative "shims/yaml"
  require_relative "shims/compact_date"
  require_relative "shims/date"
  require_relative "shims/rubygems"
end

require "ace/support/config"

CFG = Ace::Support::Config
FS = Ace::Support::Fs

# an IO that remembers what was printed to it; tty says whether it is one
class ProbeIo
  def initialize(tty)
    @lines = []
    @tty = tty
  end

  def tty?
    @tty
  end

  def puts(*args)
    args.each { |arg| @lines << arg.to_s }
  end

  def print(*args)
    args.each { |arg| @lines << arg.to_s }
  end

  def flush; end

  def lines
    @lines
  end
end

def line(name, value)
  puts "#{name}: #{value.inspect}"
end

def mkdirs(path)
  current = "."
  path.split("/").each do |part|
    current = current + "/" + part
    Dir.mkdir(current) unless Dir.exist?(current)
  end
end

PROJ = ".ace-local/ace-aot/probe/proj"
mkdirs(PROJ + "/.ace/git/worktree/x")
mkdirs(PROJ + "/lib")
mkdirs(PROJ + "/doc")

# each_with_object: FileConfigResolver#normalize_path_rules, PathRuleMatcher#extract_config
resolver = CFG::Molecules::FileConfigResolver.new
rules = [
  { "name" => "ruby", "glob" => ["lib/**/*.rb", "*.rb"], "lint" => "rubocop" },
  { name: "docs", glob: "doc/**/*", lint: "rdoc", "_config_root" => "/elsewhere" },
  { "glob" => "bin/*" },
  "not a hash",
  nil,
  7
]
normalised = resolver.send(:normalize_path_rules, rules)
line "normalize_path_rules(array)", normalised
line "normalize_path_rules(hash)", resolver.send(:normalize_path_rules, { "a" => 1 })
line "normalize_path_rules(nil)", resolver.send(:normalize_path_rules, nil)

matcher = CFG::Atoms::PathRuleMatcher.new(normalised)
%w[lib/deep/a.rb x.rb doc/x.md doc/sub/x.md bin/tool README.md].each do |path|
  matched = matcher.match(path)
  line "match(#{path})", matched && [matched.name, matched.config]
end
line "extract_config", matcher.send(:extract_config, { "glob" => "x", "_config_root" => "/y", lint: "a", _hidden: 1 })

File.write(PROJ + "/.ace/git/commit.yml", <<~YAML)
  git:
    commit:
      trailer: true
  paths:
    -
      name: ruby
      glob: lib/**/*.rb
      lint: rubocop
    -
      glob: doc/**/*
      lint: rdoc
    - not a hash
  other: kept
YAML
%w[lib/deep/a.rb doc/x.md README.md].each do |path|
  group = resolver.resolve(File.expand_path(PROJ + "/" + path), namespace: "git", filename: "commit", project_root: File.expand_path(PROJ))
  line "resolve(#{path})", [group.name.to_s.gsub(Dir.pwd, "."), File.basename(group.source.to_s), group.config, group.rule_config, group.files]
end

# reduce with a return from the block: Config#get; self.class and #merge: Config, ConfigGroup
config = CFG::Models::Config.new({ "a" => { "b" => { "c" => 1 } }, "x" => 5 }, source: "probe")
line "get(hit)", config.get(:a, "b", :c)
line "get(flat keys)", config.get(["a", "b"], "c")
line "get(missing key)", config.get("a", "zz")
line "get(non-hash step)", config.get("x", "y")
line "get(no key)", config.get("nope")
merged = config.merge({ "b" => 2 })
line "merge", [merged.inspect, merged.get("a", "b", "c"), merged.get("b"), merged == config.merge({ "b" => 2 }), merged == config]
line "with", config.with({}).to_h
line "wrap(union)", CFG::Models::Config.wrap({ "a" => 1, "l" => [1] }, { "b" => 2, "l" => [2] }, source: "probe", merge_strategy: :union)
line "wrap(replace)", CFG::Models::Config.wrap({ "l" => [1] }, { "l" => [2] })
line "wrap(nil)", CFG::Models::Config.wrap(nil, nil)

group = CFG::Models::ConfigGroup.new(name: "g", source: "s.yml", config: { "a" => 1 }, files: ["a"])
larger = group.add_file("b")
line "add_file", [larger.files, larger.file_count, larger == group.add_file("b"), larger == group, group.files]

# flatten / compact / map(&:to_s) / reject: ConfigResolver#resolve_namespace
File.write(PROJ + "/.ace/git/worktree/x/settings.yml", "scope: probe\n")
namespaced = CFG::Organisms::ConfigResolver.new(start_path: PROJ)
found = namespaced.resolve_namespace(:git, nil, " worktree ", ["x", " "], "", filename: "settings.yml")
line "resolve_namespace(cleaned)", [found.data, found.source.to_s.gsub(Dir.pwd, ".")]
begin
  namespaced.resolve_namespace("..", "git", filename: "settings.yml")
  line "resolve_namespace(traversal)", "no error"
rescue ArgumentError => e
  line "resolve_namespace(traversal)", e.message
end
begin
  namespaced.resolve_namespace(filename: ".yml")
  line "resolve_namespace(empty filename)", "no error"
rescue ArgumentError => e
  line "resolve_namespace(empty filename)", e.message
end

# gsub! with a block and String#[range]: PathExpander
ENV["ACE_AOT_PROBE"] = "set"
expander = FS::Atoms::PathExpander.new(source_dir: "/src", project_root: "/proj")
line "expand_env_vars", expander.send(:expand_env_vars, "${ACE_AOT_PROBE}/x/$ACE_AOT_PROBE/$ACE_AOT_PROBE_UNSET/${ACE_AOT_PROBE_UNSET}")
line "expand", FS::Atoms::PathExpander.expand("$ACE_AOT_PROBE/x/${ACE_AOT_PROBE}").gsub(Dir.pwd, ".")
line "resolve", expander.resolve("$ACE_AOT_PROBE/no/such/dir/file.txt")
line "join", FS::Atoms::PathExpander.join(["a", :b, nil], "c")

# Set: DirectoryTraverser#traverse
traverser = FS::Molecules::DirectoryTraverser.new(config_dir: ".ace", start_path: PROJ + "/lib")
line "traverse", traverser.traverse.map { |dir| dir.sub(Dir.pwd, ".") }
line "find_config_directories", traverser.find_config_directories.length

# respond_to? and tty?: SetupDoctor::ProviderProgress
doctor = CFG::Organisms::SetupDoctor.new
targets = [{ label: "alpha", selector: "" }, { label: "beta", selector: "" }]
[false, true].each do |tty|
  io = ProbeIo.new(tty)
  progress = CFG::Organisms::SetupDoctor::ProviderProgress.new(doctor, io, targets)
  progress.start
  progress.finish(1, { label: "beta", status: CFG::Organisms::SetupDoctor::PASS, elapsed_ms: 12 })
  progress.finish(0, { label: "alpha", status: CFG::Organisms::SetupDoctor::WARN, elapsed_ms: 3 })
  line "progress(tty=#{tty})", io.lines
end
