# frozen_string_literal: true

require "json"
require "digest"
require "socket"
require "fileutils"
require "tmpdir"
require "tempfile"
require "ace/lab/auth/session_configuration"
require "ace/support/cli/toolchain"

module Ace::Overseer::Molecules
  # Passive deployment data becomes an explicit environment for one ordinary
  # child. Files here are transient credentials, not a session state store.
  class SessionEnvironment
    BASE_KEYS = %w[HOME USER LOGNAME SHELL TERM LANG LC_ALL TZ TMPDIR PATH GEM_HOME GEM_PATH ACE_TOOLCHAIN
      HERDR_SOCKET_PATH HERDR_WORKSPACE_ID].freeze
    RESERVED = %w[ACE_TOOLCHAIN GEM_HOME GEM_PATH PATH PI_CODING_AGENT_DIR ACE_SESSION_CREDENTIALS_DIRECTORY BUNDLE_GEMFILE RUBYOPT RUBYLIB ACE_OVERSEER_EYES_CONFIG].freeze
    MANAGERS = %w[lab-overseer project-overseer].freeze
    MANAGED = %w[worker verifier reviewer integrator bootstrap-worker bootstrap-verifier].freeze
    LAUNCHER = File.expand_path("../../../../libexec", __dir__)
    MAX_BYTES = 65_536
    ENVIRONMENT_ROLES = {"reviewer" => "verifier", "bootstrap-verifier" => "verifier", "bootstrap-worker" => "worker"}.freeze

    def initialize(env: ENV, manifest_loader: -> { Ace::Lab::Molecules::InstallManifestLoader.load },
      manifest_path: Ace::Lab.install_manifest_path)
      @env, @loader, @manifest_path = env, manifest_loader, manifest_path
    end

    # `verify` receives the launch model the installed runtime resolved
    # (provider, model) before anything is created or written: an owner that
    # enforces a model policy refuses there, so no credential, environment or
    # subprocess exists for a refused launch.
    def with_environment(root:, role:, eyes_config: nil, assignment: nil, verify: nil)
      environment = @env.to_h.slice(*BASE_KEYS)
      directory = nil
      handed_off = false
      args = []
      if @env["ACE_TOOLCHAIN"] == "installed"
        selection = selection_for(root, role)
        runtime = selection.runtime
        provider = runtime.fetch("provider")
        model = runtime.fetch("model")
        verify&.call(provider: provider, model: model)
        args = ["--model", "#{provider}/#{model}"]
        [runtime.fetch("node"), runtime.fetch("pi")].each do |path|
          raise Ace::Overseer::Error, "installed runtime executable is unavailable: #{path}" unless File.executable?(path)
        end
        directory = Dir.mktmpdir("ace-session-")
        File.chmod(0o700, directory)
        auth = read_private_json(runtime.fetch("credentials"))
        raise Ace::Overseer::Error, "model provider credentials are unavailable" unless auth[provider].is_a?(Hash) && !auth[provider].empty?
        if MANAGERS.include?(role)
          args.concat(["--thinking", "medium"])
          environment = manager_environment(selection, directory, root, role, eyes_config)
        elsif MANAGED.include?(role)
          args.concat(["--thinking", "medium"])
          environment = isolated_environment(selection, directory, root, role, assignment)
        else
          write_private(File.join(directory, "auth.json"), provider => auth.fetch(provider))
          write_private(File.join(directory, "settings.json"), "defaultProjectTrust" => "never")
          environment = configured_environment(selection)
          environment.merge!("PI_CODING_AGENT_DIR" => directory, "ACE_SESSION_CREDENTIALS_DIRECTORY" => directory)
        end
      else
        environment.merge!(ProjectBundle.environment(root, env: @env)).compact!
      end
      environment["ACE_OVERSEER_EYES_CONFIG"] = eyes_config if eyes_config && !(@env["ACE_TOOLCHAIN"] == "installed" && MANAGERS.include?(role))
      Tempfile.create(["ace-environment-", ".json"]) do |file|
        file.chmod(0o600)
        file.write(JSON.generate(environment))
        file.flush
        file.fsync
        handed_off = true
        yield file.path, directory, args
      end
    rescue StandardError
      FileUtils.remove_entry(directory) if !handed_off && directory && File.directory?(directory)
      raise
    end

    # Never adopt a pre-isolation process or replay its transcript, even if
    # native Herdr still considers it a healthy executor.
    def verify_isolation!(execution, root, role, assignment)
      directory = execution["credentials_directory"]
      raise Ace::Overseer::Error, "missing managed session" unless directory &&
        File.dirname(directory) == Dir.tmpdir && File.basename(directory).start_with?("ace-session-") &&
        File.realpath(directory) == directory
      config = read_private_json(File.join(directory, "launch.json"))
      selection = selection_for(root, role)
      policy = read_private_json(selection.environment_file || "")
      unless config["assignment"] == assignment && policy["expires_at"].is_a?(Integer) && policy["expires_at"] > Time.now.to_i &&
          config["root"] == root && config["commission"] == role && config["role"] == selection.role &&
          config["runtime"] == selection.runtime && config["policy"] == selection.environment_file &&
          config["digest"] == Digest::SHA256.hexdigest(JSON.generate(policy))
        raise Ace::Overseer::Error, "managed session configuration changed"
      end
    rescue SystemCallError
      raise Ace::Overseer::Error, "managed session is unavailable"
    end

    def self.reserved_session(directory)
      metadata = %w[session.json launch.json].map do |name|
        File.open(File.join(directory, name), File::RDONLY | File::NOFOLLOW | File::NONBLOCK) do |file|
          stat = file.stat
          unless stat.file? && stat.uid == Process.uid && (stat.mode & 0o777) == 0o600 && stat.size <= MAX_BYTES
            raise Ace::Overseer::Error, "invalid private session reservation"
          end
          JSON.parse(file.read(MAX_BYTES + 1), allow_duplicate_key: false)
        end
      end
      path = metadata.first.fetch("file")
      root = metadata.last.fetch("root")
      unless path.is_a?(String) && path.start_with?("#{directory}/sessions/") && File.dirname(path, 3) == directory &&
          root.is_a?(String) && File.realpath(path) == path && path.match?(/_[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\.jsonl\z/)
        raise Ace::Overseer::Error, "invalid reserved transcript path"
      end
      File.open(path, File::RDONLY | File::NOFOLLOW | File::NONBLOCK) do |file|
        stat = file.stat
        unless stat.file? && stat.nlink == 1 && stat.uid == Process.uid && File.readlink("/proc/self/fd/#{file.fileno}") == path
          raise Ace::Overseer::Error, "invalid reserved transcript"
        end
        line = file.gets(MAX_BYTES)
        header = line&.end_with?("\n") && JSON.parse(line, allow_duplicate_key: false)
        unless header.is_a?(Hash) && header.values_at("type", "version", "id", "cwd") == ["session", 3, path[-42, 36], root]
          raise Ace::Overseer::Error, "reserved transcript identity changed"
        end
      end
      path
    rescue JSON::ParserError, KeyError, TypeError, NoMethodError, SystemCallError
      raise Ace::Overseer::Error, "private session reservation unavailable"
    end

    def verify_manager!(executor, pane, root, role)
      row = executor.pane_get(pane).parsed_json&.dig("result", "pane")
      session = row.fetch("agent_session")
      path = session.fetch("value")
      directory = File.dirname(path, 3)
      selection = selection_for(root, role)
      unless row["pane_id"] == pane && session["kind"] == "path" && session["agent"] == "pi" &&
          File.realpath(path) == path && File.dirname(directory) == Dir.tmpdir && self.class.reserved_session(directory) == path &&
          File.basename(directory).start_with?("ace-session-") && path.start_with?("#{directory}/sessions/")
        raise Ace::Overseer::Error, "manager session has no isolation evidence"
      end
      launch = read_private_json(File.join(directory, "launch.json"))
      policy = read_private_json(selection.environment_file || "")
      pid = UNIXSocket.open(File.join(directory, "manager")) do |client|
        client.getsockopt(Socket::SOL_SOCKET, Socket::SO_PEERCRED).data.unpack1("i")
      end
      processes = executor.pane_process_info(pane).parsed_json.dig("result", "process_info", "foreground_processes")
      unless processes.any? { |process| process["pid"] == pid } &&
          launch["eyesDigest"] == Digest::SHA256.file(launch.fetch("eyes")).hexdigest &&
          launch["root"] == root && launch["role"] == role && launch["runtime"] == selection.runtime &&
          launch["policy"] == selection.environment_file && policy.fetch("expires_at") > Time.now.to_i &&
          launch["digest"] == Digest::SHA256.hexdigest(JSON.generate(policy)) &&
          File.socket?(File.join(directory, "manager"))
        raise Ace::Overseer::Error, "manager isolation or policy changed"
      end
    rescue KeyError, TypeError, NoMethodError, SystemCallError
      raise Ace::Overseer::Error, "manager isolation cannot be confirmed"
    end

    def self.cleanup(directory)
      return unless directory
      # Only our exact scratch directory; never a caller's home/config root.
      unless File.absolute_path(directory) == directory && File.dirname(directory) == Dir.tmpdir.chomp(File::SEPARATOR) &&
          File.basename(directory).start_with?("ace-session-") && !File.symlink?(directory)
        raise Ace::Overseer::Error, "invalid session credential directory"
      end
      # Pi's transcript may live beside auth.json. Keep execution evidence.
      File.unlink(File.join(directory, "auth.json")) if File.file?(File.join(directory, "auth.json"))
    end

    private

    # No bearer data or configurable environment reaches Herdr. The only
    # executable on PATH is the packaged supervisor. It opens the two private
    # sources outside the executor namespaces and rechecks the policy digest.
    def isolated_environment(selection, directory, root, role, assignment)
      runtime = selection.runtime
      policy = read_private_json(selection.environment_file || "")
      project = selection.path
      git = policy.fetch("git")
      repositories = policy.values_at("repo", "fork").compact
      unless runtime.values_at("node", "provider", "model") == ["/usr/bin/node", "zai", "glm-5.4"] &&
          assignment.is_a?(String) && !assignment.empty? && policy["assignment"] == assignment &&
          policy["expires_at"].is_a?(Integer) && policy["expires_at"] > Time.now.to_i &&
          policy["role"] == selection.role && policy["commission"] == role && policy["worktree"] == root &&
          root.start_with?("#{project}/.ace-wt/") && File.realpath(root) == root &&
          dedicated_git?(git, root, selection, directory, assignment) &&
          %r{\Ahttps://[a-zA-Z0-9.-]+(?::[0-9]+)?(?:/[a-zA-Z0-9_-]+)*\z}.match?(policy["provider"]) &&
          %r{\Ahttps://[a-zA-Z0-9.-]+(?::[0-9]+)?\z}.match?(policy["origin"]) &&
          policy["repo"] && repositories.all? { |repo| %r{\A[\w-]+/[\w-]+\z}.match?(repo) } &&
          /\A[\w-]+\z/.match?(policy["account"]) && File.executable?("/usr/bin/bwrap") &&
          File.executable?(File.join(LAUNCHER, "pi"))
        raise Ace::Overseer::Error, "invalid managed session policy or runtime"
      end
      prepare_private_session(directory)
      write_private(File.join(directory, "launch.json"), "root" => root, "project" => project, "commission" => role, "assignment" => assignment,
        "role" => selection.role, "policy" => selection.environment_file, "gems" => selection.gem_home,
        "runtime" => runtime, "digest" => Digest::SHA256.hexdigest(JSON.generate(policy)))
      launcher_environment(directory, runtime)
    rescue KeyError, TypeError, SystemCallError
      raise Ace::Overseer::Error, "managed session policy is unavailable"
    end

    def prepare_private_session(directory)
      public_path = File.join(directory, "public")
      Dir.mkdir(public_path, 0o700)
      Dir.mkdir(File.join(directory, "sessions"), 0o700)
      write_private(File.join(public_path, "settings.json"), "defaultProjectTrust" => "never")
      write_private(File.join(public_path, "auth.json"), "zai" => {"type" => "api_key", "key" => "isolated"})
      write_private(File.join(public_path, "models.json"), "providers" => {"zai" => {
        "baseUrl" => "http://127.0.0.1:19081/v4", "api" => "openai-completions",
        "models" => [{"id" => "glm-5.4", "name" => "GLM 5.4", "reasoning" => true}]
      }})
    end

    def launcher_environment(directory, runtime)
      {"PATH" => LAUNCHER, "PI_CODING_AGENT_DIR" => directory, "ACE_TOOLCHAIN" => "installed",
       "HERDR_SOCKET_PATH" => runtime.fetch("herdr").fetch("socket"),
       "ACE_ISOLATED_LAUNCHER" => File.join(LAUNCHER, "isolated.mjs")}
    end

    def manager_environment(selection, directory, root, role, eyes)
      runtime = selection.runtime
      policy = read_private_json(selection.environment_file || "")
      unless selection.path == root && File.realpath(root) == root &&
          policy["root"] == root && policy["role"] == role && [true, false].include?(policy["hold"]) &&
          policy["expires_at"].is_a?(Integer) && policy["expires_at"] > Time.now.to_i &&
          %r{\Ahttps://[a-zA-Z0-9.-]+(?::[0-9]+)?(?:/[a-zA-Z0-9_-]+)*\z}.match?(policy["provider"]) &&
          runtime.values_at("node", "provider", "model") == ["/usr/bin/node", "zai", "glm-5.4"] &&
          /\A[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}\z/.match?(policy["recipient"]) &&
          /\A[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}\z/.match?(policy["captain"]) &&
          File.directory?(policy.fetch("home")) && File.realpath(policy["home"]) == policy["home"] &&
          eyes == File.join(root, ".ace-local/overseer/eyes.json") && File.realpath(eyes) == eyes &&
          File.executable?("/usr/bin/bwrap") && File.executable?(File.join(LAUNCHER, "pi"))
        raise Ace::Overseer::Error, "invalid manager policy or runtime"
      end
      config = read_private_json(eyes)
      unless config["scope"] == "all" && config["recipient"] == policy["recipient"]
        raise Ace::Overseer::Error, "wrong manager observation scope"
      end
      prepare_private_session(directory)
      write_private(File.join(directory, "public", "eyes.json"), config.slice("scope", "recipient"))
      write_private(File.join(directory, "launch.json"), "root" => root, "role" => role,
        "policy" => selection.environment_file, "gems" => selection.gem_home,
        "runtime" => runtime, "eyes" => eyes, "eyesDigest" => Digest::SHA256.file(eyes).hexdigest,
        "prompt" => Ace::Overseer::Atoms::StartContract::FIRST_TURN_PROMPT,
        "digest" => Digest::SHA256.hexdigest(JSON.generate(policy)))
      launcher_environment(directory, runtime)
    rescue KeyError, TypeError, SystemCallError
      raise Ace::Overseer::Error, "managed session policy is unavailable"
    end

    # A complete, dedicated common directory is required. A project,
    # ancestor, sibling checkout, symlink or partial copy is never a substitute.
    def dedicated_git?(git, root, selection, directory, assignment)
      return false unless File.realpath(git) == git && File.basename(git) == "git" &&
        File.basename(File.dirname(git)) == assignment
      runtime = selection.runtime
      document = @loader.call
      scopes = ([document["coordinator"]] + document.fetch("projects")).compact
      protected_paths = scopes.flat_map { |scope| [scope.fetch("path"), *scope.fetch("environment_files", {}).values] }
      protected_paths.concat([directory, selection.gem_home, runtime.fetch("credentials"), @manifest_path,
        runtime.fetch("herdr").fetch("socket"), *runtime.fetch("path"), "/usr", LAUNCHER])
      return false if protected_paths.any? do |item|
        path = File.exist?(item) ? File.realpath(item) : File.expand_path(item)
        git == path || git.start_with?("#{path}/") || path.start_with?("#{git}/")
      end
      pointer = File.join(root, ".git")
      return false unless File.realpath(pointer) == pointer && File.file?(pointer)
      prefix = "gitdir: #{selection.path}/.git/worktrees/"
      entry = File.read(pointer, 4096).to_s.chomp
      name = entry.delete_prefix(prefix)
      return false unless entry.start_with?(prefix) && /\A[\w-][\w.-]*\z/.match?(name)
      linked = File.join(git, "worktrees", name)
      return false unless Dir.children(File.join(git, "worktrees")) == [name] &&
        File.realpath(linked) == linked && %w[objects refs].all? do |key|
          path = File.join(git, key)
          File.directory?(path) && File.realpath(path) == path
        end
      return false if %w[alternates http-alternates].any? { |key| File.exist?(File.join(git, "objects/info", key)) }
      [File.join(git, "config"), *%w[commondir HEAD gitdir].map { |file| File.join(linked, file) }].all? do |path|
        File.realpath(path) == path && File.file?(path) && File.stat(path).nlink == 1
      end && File.read(File.join(linked, "gitdir"), 4096).to_s.chomp == pointer &&
        File.read(File.join(linked, "commondir"), 4096).to_s.chomp == "../.."
    end

    def selection_for(root, role)
      raise Ace::Overseer::Error, "installed deployment manifest is unavailable" unless File.file?(@manifest_path)
      document = @loader.call
      project = ([document["coordinator"]] + document.fetch("projects")).compact.find do |entry|
        root == entry["path"] || root.start_with?("#{entry['path']}/.ace-wt/")
      end
      raise Ace::Overseer::Error, "execution directory is not a configured project" unless project
      Ace::Lab::Auth::SessionConfiguration.new(loader: -> { document }).resolve(
        project: project.fetch("id"), role: ENVIRONMENT_ROLES.fetch(role, role))
    end

    def configured_environment(selection)
      environment = @env.to_h.slice(*BASE_KEYS)
      if selection.environment_file
        values = read_private_json(selection.environment_file)
        unless values.all? { |key, value| key.match?(/\A[A-Za-z_][A-Za-z0-9_]*\z/) && value.is_a?(String) && !value.include?("\0") } &&
            (values.keys & RESERVED).empty? && values.keys.none? { |key| key.start_with?("BUNDLE", "BUNDLER_") }
          raise Ace::Overseer::Error, "role environment contains invalid or reserved variables"
        end
        environment.merge!(values)
      end
      runtime = selection.runtime
      environment.merge("HERDR_SOCKET_PATH" => runtime.fetch("herdr").fetch("socket"),
        "ACE_TOOLCHAIN" => "installed", "GEM_HOME" => selection.gem_home,
        "GEM_PATH" => selection.gem_home,
        "PATH" => ([File.join(selection.gem_home, "bin"), File.dirname(runtime.fetch("node")), File.dirname(runtime.fetch("pi"))] + runtime.fetch("path")).uniq.join(File::PATH_SEPARATOR))
    end

    def read_private_json(path)
      File.open(path, File::RDONLY | File::NOFOLLOW | File::NONBLOCK) do |file|
        stat = file.stat
        unless stat.file? && [0, Process.uid].include?(stat.uid) && (stat.mode & 0o777) == 0o600 && stat.size <= MAX_BYTES
          raise Ace::Overseer::Error, "credential source must be a private regular file"
        end
        value = JSON.parse(file.read(MAX_BYTES + 1), create_additions: false, max_nesting: 8)
        raise Ace::Overseer::Error, "credential source must be a JSON object" unless value.is_a?(Hash)
        value
      end
    rescue JSON::ParserError, SystemCallError
      raise Ace::Overseer::Error, "configured credential source is unavailable or invalid"
    end

    def write_private(path, value)
      File.open(path, File::WRONLY | File::CREAT | File::EXCL, 0o600) { |file| file.write(JSON.generate(value)) }
    end
  end
end
