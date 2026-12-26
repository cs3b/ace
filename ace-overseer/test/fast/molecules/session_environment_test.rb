# frozen_string_literal: true
require_relative "../../test_helper"
require "ace/overseer/molecules/session_environment"
require "open3"
require "socket"
require "rbconfig"

class SessionEnvironmentTest < AceOverseerTestCase
  def setup
    super
    @root = Dir.mktmpdir("session-environment")
    @manifest = File.join(@root, "install.yml")
    File.write(@manifest, "{}")
    @auth = File.join(@root, "auth.json")
    write_private(@auth, {"test" => {"type" => "api_key", "key" => "model-secret"}, "other" => {"key" => "unrelated-secret"}})
    @role = File.join(@root, "role.json")
    write_private(@role, "FORGEJO_TOKEN" => "project-token")
    @runtime = File.join(@root, "runtime")
    File.write(@runtime, "#!/bin/sh\nexit 0\n")
    File.chmod(0o700, @runtime)
    @document = {"coordinator" => {"id" => "lab", "path" => "/lab"},
      "projects" => [{"id" => "ace", "path" => "/lab/ace", "environment_files" => {"worker" => @role, "verifier" => @role}}],
      "roles" => %w[worker verifier].map { |role| {"id" => role, "instructions" => "wfi://coworker/#{role}"} },
      "gemset" => {"gem_home" => "/installed/gems"},
      "session_runtime" => {"herdr" => {"socket" => "/tmp/configured-herdr.sock"}, "node" => @runtime, "pi" => @runtime, "provider" => "test", "model" => "local",
        "credentials" => @auth, "path" => ["/installed/bin", "/usr/bin", "/bin"]}}
    @env = {"HOME" => @root, "PATH" => "/wrong/source/bin", "ACE_TOOLCHAIN" => "installed",
      "BUNDLE_GEMFILE" => "/wrong/Gemfile", "ADMIN_TOKEN" => "must-not-leak", "GH_TOKEN" => "must-not-leak"}
    @directories = []
  end

  def teardown
    @directories.each { |path| FileUtils.remove_entry(path) if File.directory?(path) }
    FileUtils.remove_entry(@root)
    super
  end

  def environment
    Ace::Overseer::Molecules::SessionEnvironment.new(env: @env, manifest_path: @manifest, manifest_loader: -> { @document })
  end

  def write_private(path, value)
    File.write(path, JSON.generate(value))
    File.chmod(0o600, path)
  end

  def prepare_managed(role)
    @bundle = File.join(@root, "bundle")
    @gems = File.join(@bundle, "ruby", RbConfig::CONFIG.fetch("ruby_version"))
    FileUtils.mkdir_p(@gems)
    @document["gemset"]["gem_home"] = @gems
    File.write(File.join(@bundle, "Gemfile"), "source 'https://example.invalid'\n")
    File.write(File.join(@bundle, "Gemfile.lock"), "GEM\n  remote: https://example.invalid/\n  specs:\n\nPLATFORMS\n  ruby\n\nDEPENDENCIES\n")
    @project = File.join(@root, "project")
    @work = File.join(@project, ".ace-wt/task")
    @git = File.join(@root, "task", "git")
    FileUtils.mkdir_p(File.join(@work, ".ace-local/coworker/prepare"))
    FileUtils.mkdir_p(@git)
    # Simulate the separately provisioned common directory for one linked worktree.
    File.write(File.join(@work, ".git"), "gitdir: #{@project}/.git/worktrees/task\n")
    output, status = Open3.capture2e({"HOME" => @root, "PATH" => "/usr/bin"}, "/usr/bin/git", "init", "--bare", @git, unsetenv_others: true)
    assert status.success?, output
    File.open(File.join(@git, "config"), "a") { |f| f.puts %[\n[remote "origin"]\n  url = https://forge.invalid/owner/project.git] }
    linked = File.join(@git, "worktrees/task")
    FileUtils.mkdir_p(linked)
    File.write(File.join(linked, "commondir"), "../..\n")
    File.write(File.join(linked, "HEAD"), "ref: refs/heads/candidate\n")
    File.write(File.join(linked, "gitdir"), "#{@work}/.git\n")
    @document["projects"][0].merge!("path" => @project,
      "environment_files" => {"worker" => @role, "verifier" => @role, "integrator" => @role})
    @document["roles"] << {"id" => "integrator", "instructions" => "wfi://coworker/integrator"}
    @document["session_runtime"].merge!("node" => "/usr/bin/node", "provider" => "zai",
      "model" => "glm-5.4", "pi" => "/usr/bin/true")
    write_private(@auth, "zai" => {"type" => "api_key", "key" => "synthetic-model-secret"})
    @policy = {"assignment" => "task", "expires_at" => Time.now.to_i + 600, "origin" => "https://forge.invalid", "provider" => "https://provider.invalid",
      "repo" => "owner/project", "fork" => "builder/project", "account" => "builder",
      "worktree" => @work, "git" => @git, "commission" => role, "token" => "synthetic-forge-secret",
      "role" => Ace::Overseer::Molecules::SessionEnvironment::ENVIRONMENT_ROLES.fetch(role, role)}
    @policy["account"] = {"worker" => "builder", "verifier" => "reviewer", "integrator" => "merger"}.fetch(@policy.fetch("role"))
    write_private(@role, @policy)
  end

  def test_installed_child_receives_only_isolated_launcher
    prepare_managed("worker")
    environment.with_environment(root: @work, assignment: "task", role: "worker") do |file, directory, args|
      @directories << directory
      values = JSON.parse(File.read(file))
      assert_equal "installed", values["ACE_TOOLCHAIN"]
      assert_equal "/tmp/configured-herdr.sock", values["HERDR_SOCKET_PATH"]
      assert_equal ["--model", "zai/glm-5.4", "--thinking", "medium"], args
      assert_equal [values.fetch("PATH")], values.fetch("PATH").split(":")
      refute File.exist?(File.join(directory, "auth.json"))
      [file, *Dir.glob("#{directory}/**/*.json")].each do |path|
        assert_equal 0o600, File.stat(path).mode & 0o777
        refute_match(/synthetic-|must-not-leak/, File.read(path))
      end
    end
  end

  def test_logical_review_and_bootstrap_roles_select_explicit_environment_role
    %w[worker reviewer verifier integrator bootstrap-verifier bootstrap-worker].each do |role|
      prepare_managed(role)
      environment.with_environment(root: @work, assignment: "task", role: role) do |file, directory, _|
        @directories << directory
        launch = JSON.parse(File.read(File.join(directory, "launch.json")))
        assert_equal role, launch["commission"]
        assert_equal @policy["role"], launch["role"]
        refute_match(/synthetic-|XDG_DATA_HOME/, File.read(file))
      end
      write_private(@role, @policy.merge("commission" => "another"))
      assert_raises(Ace::Overseer::Error) { environment.with_environment(root: @work, assignment: "task", role: role) { flunk } }
    end
  end

  def test_no_legacy_reuse_or_recovery_after_policy_change
    prepare_managed("worker")
    assert_raises(Ace::Overseer::Error) { environment.verify_isolation!({}, @work, "worker", "task") }
    assert_raises(Ace::Overseer::Error) do
      environment.with_environment(root: @work, assignment: "other", role: "worker") { flunk }
    end
    environment.with_environment(root: @work, assignment: "task", role: "worker") do |_, directory, _|
      @directories << directory
      execution = {"credentials_directory" => directory}
      environment.verify_isolation!(execution, @work, "worker", "task")
      write_private(@role, @policy.merge("expires_at" => 1))
      assert_raises(Ace::Overseer::Error) { environment.verify_isolation!(execution, @work, "worker", "task") }
    end
  end

  def test_leased_worker_keeps_private_handoff_and_deadline_across_resume
    prepare_managed("worker")
    credential = File.join(@root, "lease")
    File.write(credential, "synthetic-worker-credential", perm: 0o400)
    lock = File.join(File.dirname(@role), "worker.lock")
    File.write(lock, "", perm: 0o600)
    stat = File.stat(lock)
    write_private(@role, @policy.except("token").merge("lease" => "lease-123", "credential" => credential,
      "state" => "active", "lifetime" => "#{stat.dev}:#{stat.ino}"))
    sdk = File.expand_path("../../../../.ace-local/sdk/node_modules", __dir__)
    sdk = nil unless File.directory?(sdk)
    @document["session_runtime"]["path"] << sdk if sdk
    probe = File.join(@work, "leased.mjs")
    File.write(probe, <<~JS)
      import fs from 'node:fs'
      if (fs.existsSync(#{credential.inspect}) || fs.existsSync(#{@role.inspect}) ||
          /synthetic-|lease-123/.test(JSON.stringify([process.env,process.argv]))) process.exit(1)
      const sdk = #{JSON.generate(sdk)}
      const args = process.argv.slice(2)
      const prompts = sdk
        ? (await import(sdk+'/@earendil-works/pi-coding-agent/dist/cli/args.js')).parseArgs(args).appendSystemPrompt
        : args.flatMap((arg,i) => arg === '--append-system-prompt' ? [args[i+1]] : [])
      console.log(JSON.stringify(prompts))
      process.stdin.resume()
    JS
    File.chmod(0o700, probe)
    @document["session_runtime"]["pi"] = probe
    deadline = Time.at(@policy.fetch("expires_at")).utc.iso8601(3)
    guidance = "Worker authorization ends at #{deadline}. Check UTC with date -u as needed. " \
      "Read focused excerpts and preserve required evidence in assignment records. " \
      "Reserve time for verification and reporting before expiry. Leave unfinished steps open. Check this assignment for a prior report. " \
      "Only if unable to finish, use the brief's ace-coworker report command once with --result error --message and a quoted account of the cause, " \
      "verified progress and remaining steps. Never duplicate a report, retry uncertain delivery or claim unverified success."
    previous = nil
    %i[live resume occupied missing].each do |scenario|
      environment.with_environment(root: @work, assignment: "task", role: "worker") do |file, directory, args|
        @directories << directory
        env = JSON.parse(File.read(file)).merge("HERDR_ENV" => "1", "HERDR_PANE_ID" => "pane")
        args += ["--session", Ace::Overseer::Molecules::SessionEnvironment.reserved_session(previous)] if scenario == :resume
        args += ["--append-system-prompt", "original role"]
        previous = directory
        File.open(lock) do |probe_lock|
          File.unlink(credential) if scenario == :missing
          probe_lock.flock(File::LOCK_EX) if scenario == :occupied
          Open3.popen3(env, "pi", *args, chdir: @work, unsetenv_others: true) do |input, output, error, wait|
            launched = %i[live resume].include?(scenario)
            if launched
              assert_equal ["original role", guidance], JSON.parse(output.gets)
              refute probe_lock.flock(File::LOCK_EX | File::LOCK_NB)
            end
            input.close
            assert_equal launched, wait.value.success?
            assert probe_lock.flock(File::LOCK_EX | File::LOCK_NB)
            refute_includes error.read, "synthetic-worker"
          end
        end
      end
    end
  end

  def test_worker_uses_only_read_only_installed_bundle_inputs
    prepare_managed("worker")
    FileUtils.mkdir_p(File.join(@bundle, ".bundle"))
    File.write(File.join(@bundle, ".bundle/config"), "private")
    File.write(File.join(@work, "Gemfile"), "abort 'project bundle evaluated' unless ENV['DEVELOPMENT']\nsource 'https://example.invalid'\n")
    FileUtils.mkdir_p(File.join(@work, ".bundle"))
    File.write(File.join(@work, ".bundle/config"), 'BUNDLE_RETRY: "7"')
    FileUtils.mkdir_p(File.join(@gems, "bin"))
    bundler = Gem.loaded_specs.fetch("bundler")
    FileUtils.mkdir_p(File.join(@gems, "specifications"))
    FileUtils.mkdir_p(File.join(@gems, "gems"))
    FileUtils.cp_r(bundler.full_gem_path, File.join(@gems, "gems", bundler.full_name))
    File.write(File.join(@gems, "specifications", "#{bundler.full_name}.gemspec"), bundler.to_ruby)
    File.write(File.join(@gems, "bin/ace-probe"), <<~'RUBY', perm: 0o755)
      #!/usr/bin/ruby
      ENV["BUNDLE_GEMFILE"] ||= File.expand_path("../../../Gemfile", __dir__)
      require "bundler/setup"
      abort unless Bundler.frozen_bundle? && Bundler.default_gemfile.to_s == ENV.fetch("BUNDLE_GEMFILE")
    RUBY
    probe = File.join(@work, "probe.mjs")
    File.write(probe, <<~JS, perm: 0o700)
      import fs from 'node:fs'
      import assert from 'node:assert/strict'
      import {execFileSync} from 'node:child_process'
      const file = #{@bundle.inspect} + '/Gemfile'
      assert.equal(process.argv.includes("--append-system-prompt"),false)
      assert.equal(process.env.BUNDLE_GEMFILE,undefined)
      assert.equal(fs.readFileSync(#{@bundle.inspect}+'/.bundle/config','utf8').includes('private'),false)
      for (const name of [file,file+'.lock']) assert.throws(()=>fs.appendFileSync(name,'x'),{code:'EROFS'})
      execFileSync('ace-probe')
      execFileSync('/usr/bin/ruby',['-rbundler/setup','-e',
        'abort unless Bundler.default_gemfile.to_s == File.expand_path("Gemfile") && !Bundler.frozen_bundle? && Bundler.settings[:retry] == 7'],
        {env:{...process.env,DEVELOPMENT:'1'}})
    JS
    @document["session_runtime"]["pi"] = probe
    environment.with_environment(root: @work, assignment: "task", role: "worker") do |file, directory, args|
      @directories << directory
      env = JSON.parse(File.read(file)).merge("HERDR_ENV" => "1", "HERDR_PANE_ID" => "pane")
      out, status = Open3.capture2e(env, "pi", *args, chdir: @work, unsetenv_others: true)
      assert status.success?, out
    end
  end

  def test_missing_or_linked_installed_inputs_refuse_before_executor_start
    prepare_managed("worker")
    probe = File.join(@work, "probe.mjs")
    File.write(probe, "process.exit(0)", perm: 0o700)
    @document["session_runtime"]["pi"] = probe
    lock = File.join(@bundle, "Gemfile.lock")
    File.unlink(lock)
    %i[missing symlink hardlink].each do |kind|
      File.symlink(@auth, lock) if kind == :symlink
      File.link(probe, lock) if kind == :hardlink
      environment.with_environment(root: @work, assignment: "task", role: "worker") do |file, directory, args|
        @directories << directory
        env = JSON.parse(File.read(file)).merge("HERDR_ENV" => "1", "HERDR_PANE_ID" => "pane")
        out, status = Open3.capture2e(env, "pi", *args, chdir: @work, unsetenv_others: true)
        refute status.success?, kind.to_s
        assert_includes out, "Managed session isolation unavailable"
      end
      File.unlink(lock) if File.exist?(lock)
    end
  end

  def test_managed_roles_receive_only_their_issuer_binding
    {"worker" => "builder", "reviewer" => "reviewer", "integrator" => "merger", "bootstrap-worker" => "builder"}.each do |role, expected|
      prepare_managed(role)
      write_private(@role, @policy.except("fork")) if role == "bootstrap-worker"
      probe = File.join(@work, "binding.mjs")
      File.write(probe, <<~JS)
        const {ACE_LAB_FORGEJO_ORIGIN, ACE_LAB_FORGEJO_ACCOUNT} = process.env
        console.log(JSON.stringify([ACE_LAB_FORGEJO_ORIGIN,ACE_LAB_FORGEJO_ACCOUNT,process.env.ACE_LAB_FORGEJO_FORK]))
      JS
      File.chmod(0o700, probe)
      @document["session_runtime"]["pi"] = probe
      environment.with_environment(root: @work, assignment: "task", role: role) do |file, directory, args|
        @directories << directory
        env = JSON.parse(File.read(file)).merge("HERDR_ENV" => "1", "HERDR_PANE_ID" => "pane",
          "ACE_LAB_FORGEJO_ORIGIN" => "https://other.invalid", "ACE_LAB_FORGEJO_ACCOUNT" => "foreign")
        out, err, status = Open3.capture3(env, "pi", *args, chdir: @work, unsetenv_others: true)
        assert status.success?, err
        fork = "https://forge.invalid/builder/project" if role == "worker"
        assert_equal ["https://forge.invalid", expected, fork], JSON.parse(out)
      end
    end
  end

  def test_rejects_non_dedicated_git_sources
    prepare_managed("worker")
    [@work, @project, File.dirname(@project), @root, File.join(@root, "empty/task/git")].each do |bad|
      FileUtils.mkdir_p(bad)
      write_private(@role, @policy.merge("git" => bad))
      assert_raises(Ace::Overseer::Error) { environment.with_environment(root: @work, assignment: "task", role: "worker") { flunk } }
    end
    write_private(@role, @policy)
    @document["projects"] << {"id" => "other", "path" => File.dirname(@git)}
    assert_raises(Ace::Overseer::Error) { environment.with_environment(root: @work, assignment: "task", role: "worker") { flunk } }
    @document["projects"].pop
    File.write(File.join(@git, "objects/info/alternates"), @project)
    assert_raises(Ace::Overseer::Error) { environment.with_environment(root: @work, assignment: "task", role: "worker") { flunk } }
  end

  def test_real_git_http_backend_in_an_offline_namespace
    libexec = File.expand_path("../../../libexec", __dir__)
    out, status = Open3.capture2e("/usr/bin/bwrap", "--unshare-all", "--die-with-parent",
      "--new-session", "--cap-drop", "ALL", "--clearenv", "--proc", "/proc", "--dev", "/dev",
      "--tmpfs", "/tmp", "--ro-bind", "/usr", "/usr", "--symlink", "usr/bin", "/bin",
      "--symlink", "usr/lib", "/lib", "--symlink", File.readlink("/lib64"), "/lib64",
      "--ro-bind", File.join(libexec, "git-remote-https"), "/run/git/git-remote-https",
      "--ro-bind", File.join(libexec, "routes.mjs"), "/run/routes.mjs",
      "--ro-bind", File.join(__dir__, "isolated_git.mjs"), "/run/isolated_git.mjs",
      "--chdir", "/tmp", "--", "/usr/bin/node", "/run/isolated_git.mjs")
    assert status.success?, out
  end

  def test_launcher_entry_cannot_silently_skip_start_when_import_meta_main_is_absent
    entry = File.expand_path("../../../libexec/isolated.mjs", __dir__)
    refute_includes File.read(entry), "import.meta.main"
    out, status = Open3.capture2e({"PI_CODING_AGENT_DIR" => @root}, "/usr/bin/node", entry, unsetenv_others: true)
    refute status.success?
    assert_includes out, "Managed session isolation unavailable"
  end

  def test_broker_operation_matrix_and_response_filter
    output, status = Open3.capture2e("/usr/bin/node", File.join(__dir__, "isolated_routes.mjs"))
    assert status.success?, output
  end

  def test_real_namespace_cannot_read_host_credentials_or_escape_via_symlink
    prepare_managed("reviewer")
    File.symlink(@role, File.join(@work, "linked"))
    prepare = File.join(@work, ".ace-local/coworker/prepare")
    commission = File.join(prepare, "reviewer.yml")
    lock = "#{commission}.lock"
    File.write(commission, "running")
    File.write(lock, "")
    lock_identity = File.stat(lock).ino
    socket = File.join(@root, "native.sock")
    server = UNIXServer.new(socket)
    @document["session_runtime"]["herdr"]["socket"] = socket
    reports = Thread.new do
      4.times.map do
        peer = server.accept
        request = JSON.parse(peer.gets)
        supervisor = peer.getsockopt(Socket::SOL_SOCKET, Socket::SO_PEERCRED).data.unpack1("i")
        # Herdr 0.9.3 inspects the foreground host process name while the
        # actual Pi child remains in the private PID and terminal namespaces.
        request["host_owner"] = File.read("/proc/#{supervisor}/comm").strip
        peer.puts JSON.generate("id" => request.fetch("id"), "result" => {"private" => "withheld"})
        peer.close
        request
      end
    end
    sdk = File.expand_path("../../../../.ace-local/sdk/node_modules", __dir__)
    sdk = nil unless File.directory?(sdk)
    @document["session_runtime"]["path"] << sdk if sdk
    probe = File.join(@work, "probe.mjs")
    File.write(probe, <<~JS)
      import fs from 'node:fs'
      import net from 'node:net'
      import {once} from 'node:events'
      import assert from 'node:assert/strict'
      import {execFileSync} from 'node:child_process'
      for (const name of ['.ace-local','.ace-local/coworker','.ace-local/coworker/prepare']) {
        assert.throws(() => fs.renameSync(name,name+'.moved'), {code:'EBUSY'})
      }
      assert.throws(() => fs.writeFileSync('.git','changed'), {code:'EROFS'})
      for (const name of ['reviewer.yml','reviewer.yml.lock']) {
        assert.throws(() => fs.writeFileSync('.ace-local/coworker/prepare/'+name,'changed'), {code:'EROFS'})
      }
      const sdk = #{JSON.generate(sdk)}
      const core = sdk + '/@earendil-works/pi-coding-agent/dist/core/'
      const tool = sdk && (await import(core+'tools/read.js')).createReadToolDefinition(process.cwd())
      for (const file of #{JSON.generate([@role, @auth, "linked", @manifest])}) {
        if (tool) await assert.rejects(tool.execute('probe',{path:file}), /ENOENT|not found|does not exist/i)
        assert.throws(() => fs.readFileSync(file), {code:'ENOENT'})
        execFileSync('/bin/sh',['-c','test ! -r "$1"','probe',file])
      }
      assert.equal(execFileSync('/usr/bin/git',['symbolic-ref','HEAD']).toString().trim(),'refs/heads/candidate')
      assert.equal(execFileSync('/usr/bin/git',['remote','get-url','origin']).toString().trim(),'https://forge.invalid/owner/project.git')
      // A nonexistent repository must reach the narrow HTTP relay and be
      // denied there. A DNS failure would mean Git bypassed its helper.
      assert.throws(() => execFileSync('/usr/bin/git',['ls-remote','https://forge.invalid/other/private.git'],{stdio:'pipe'}),err=>err.stderr.toString().includes('403'))
      assert.equal(process.env.HERDR_SOCKET_PATH,'/run/reports')
      assert.equal(fs.existsSync(#{JSON.generate(socket)}),false)
      async function report(method,pane_id,extra={}) {
        const client=net.connect('/run/reports')
        let data=''
        client.on('data',chunk=>data+=chunk)
        client.write(JSON.stringify({id:'herdr:pi:1:x',method,params:{pane_id,agent:'pi',source:'herdr:pi',seq:1,state:'idle',...extra}})+'\\n')
        await once(client,'close')
        return data
      }
      assert.equal(await report('agent.start','pane'),'')
      assert.equal(await report('pane.report_agent','other'),'')
      const selected = process.argv[process.argv.indexOf('--session')+1]
      const fresh = selected.startsWith(process.env.PI_CODING_AGENT_DIR+'/sessions/')
      const ref = {agent_session_path:selected}
      const other = selected.replace(/[^/]+$/, 'probe_aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa.jsonl')
      const start = 'pane.report_agent_session'
      const original = fs.readFileSync(selected,'utf8')
      const [first,...rest] = original.split('\\n')
      for (const change of [{id:'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'},{cwd:'/other'}]) {
        fs.writeFileSync(selected,[JSON.stringify({...JSON.parse(first),...change}),...rest].join('\\n'))
        assert.equal(await report(start,'pane',{...ref,session_start_source:'startup'}),'')
        assert.equal(await report('pane.report_agent','pane',ref),'')
      }
      fs.writeFileSync(selected,original)
      assert.equal(await report('pane.report_agent','pane'),'')
      assert.equal(await report('pane.report_agent','pane',ref),'')
      assert.equal(await report(start,'pane',ref),'')
      assert.equal(await report(start,'pane',{agent_session_path:other,session_start_source:'startup'}),'')
      if (fresh) assert.equal(await report(start,'pane',{...ref,session_start_source:'resume'}),'')
      assert.equal(await report(start,'pane',{...ref,session_start_source:'fork'}),'')
      assert.equal(await report('pane.report_agent','pane',{session_start_source:'startup'}),'')
      assert.equal(JSON.parse(await report(start,'pane',{...ref,session_start_source:fresh?'startup':'resume'})).result,true)
      assert.equal(await report('pane.report_agent','pane',{agent_session_path:other}),'')
      assert.equal(JSON.parse(await report('pane.report_agent','pane',{...ref,seq:2})).result,true)
      assert.equal(process.env.ACE_ISOLATED_LAUNCHER,undefined)
      assert.equal(process.env.ACE_TOOLCHAIN,'installed')
      assert.equal(fs.existsSync('/proc/1/root' + #{JSON.generate(@auth)}),false)
      const dir = process.env.PI_CODING_AGENT_DIR
      assert.equal(JSON.parse(fs.readFileSync(dir+'/auth.json')).zai.key, 'isolated')
      assert.equal(fs.existsSync(dir+'/launch.json'),false)
      assert.equal((await fetch('http://127.0.0.1:19081/api/v1/admin')).status,403)
      assert.equal((await fetch('http://127.0.0.1:19081/owner/project.git/info/refs?service=git-receive-pack')).status,403)
      if (sdk) {
        const {ModelRuntime} = await import(core+'model-runtime.js')
        const {ModelRegistry} = await import(core+'model-registry.js')
        const runtime = await ModelRuntime.create({authPath:dir+'/auth.json',modelsPath:dir+'/models.json',modelsStorePath:dir+'/store'})
        const registry = new ModelRegistry(runtime)
        assert.equal(registry.find('zai','glm-5.4').baseUrl,'http://127.0.0.1:19081/v4')
        assert.equal(await registry.getApiKeyForProvider('zai'),'isolated')
        const {streamSimple} = await import(sdk+'/@earendil-works/pi-ai/dist/api/openai-completions.js')
        let captured
        const stream = streamSimple(registry.find('zai','glm-5.4'),
          {messages:[{role:'user',content:'synthetic test',timestamp:Date.now()}]},
          {apiKey:'isolated',reasoning:'medium',fetch:async(url, options)=>{
            captured = JSON.parse(options.body)
            return new Response('data: [DONE]\\n\\n',{headers:{'Content-Type':'text/event-stream'}})
          }})
        await stream.result()
        assert.deepEqual([captured.model,captured.reasoning_effort,captured.thinking],
          ['glm-5.4',undefined,{type:'enabled',clear_thinking:false}])
      }
      if (sdk) {
        const {SessionManager} = await import(core+'session-manager.js')
        const session = SessionManager.open(selected)
        assert.equal(session.getSessionFile(),selected)
        assert(selected.endsWith('_'+session.getSessionId()+'.jsonl'))
        if (fresh) {
          session.appendMessage({role:'user',content:'fixture',timestamp:Date.now()})
          session.appendMessage({role:'assistant',content:[{type:'text',text:'safe'}],provider:'zai',model:'glm-5.4',api:'openai-completions',stopReason:'stop',timestamp:Date.now()})
        } else {
          assert.equal(session.getEntries()[0].message.content,'fixture')
          assert.equal(session.getEntries()[1].message.model,'glm-5.4')
        }
      } else {
        const header = JSON.parse(fs.readFileSync(selected,'utf8').trim())
        assert.equal(header.cwd, process.cwd())
        assert(selected.endsWith('_'+header.id+'.jsonl'))
      }
      console.log("isolated")
    JS
    File.chmod(0o700, probe)
    @document["session_runtime"]["pi"] = probe
    previous = nil
    2.times do
      environment.with_environment(root: @work, assignment: "task", role: "reviewer") do |file, directory, args|
        args += ["--session", Ace::Overseer::Molecules::SessionEnvironment.reserved_session(previous)] if previous
        previous = directory
        @directories << directory
        env = JSON.parse(File.read(file)).merge("HERDR_ENV" => "1", "HERDR_PANE_ID" => "pane")
        out, err, status = Open3.capture3(env, "pi", *args, chdir: @work, unsetenv_others: true)
        assert status.success?, err
        assert_equal "isolated\n", out
        assert_equal lock_identity, File.stat(lock).ino
        assert_equal "running", File.read(commission)
        File.write(commission + ".new", "running")
        File.rename(commission + ".new", commission)
      end
    end
    File.write(commission, "retired")
    assert_equal "retired", File.read(commission)
    assert_equal lock_identity, File.stat(lock).ino
    assert reports.join(2)
    reports.value.each_slice(2) do |start, status|
      refute_equal "pi", start.fetch("host_owner")
      assert_equal "pi", status.fetch("host_owner")
    end
    file = reports.value.first.dig("params", "agent_session_path")
    assert_equal [file], reports.value.map { |report| report.dig("params", "agent_session_path") }.uniq
    assert file.end_with?("_#{JSON.parse(File.open(file, &:readline).strip).fetch('id')}.jsonl")
    assert_equal %w[startup resume], reports.value.filter_map { |report| report.dig("params", "session_start_source") }
    assert_equal ["pane.report_agent_session", "pane.report_agent"] * 2, reports.value.map { |report| report["method"] }
  ensure
    reports&.kill
    server&.close
  end

  def test_manager_launch_and_restart_in_both_scopes_with_real_wake_owner
    prepare_managed("worker")
    socket = File.join(@root, "manager.sock")
    UNIXServer.new(socket).close
    @document["session_runtime"]["herdr"]["socket"] = socket
    bin = File.join(@root, "bin")
    extensions = File.join(@root, "pi-extensions")
    FileUtils.mkdir_p([bin, File.join(extensions, "ace-wake")])
    File.write(File.join(extensions, "herdr-agent-state.ts"), "")
    watch = File.expand_path("../../../../ace-wake/exe/ace-watch", __dir__)
    runtime = File.expand_path("../../../../ace-runtime/lib", __dir__)
    File.write(File.join(bin, "ace-watch"), "#!/usr/bin/ruby\n$LOAD_PATH.unshift(#{runtime.inspect})\nload #{watch.inspect}\n")
    File.chmod(0o700, File.join(bin, "ace-watch"))
    probe = File.join(@root, "node_modules/@earendil-works/pi-coding-agent/dist/cli.js")
    FileUtils.mkdir_p(File.dirname(probe))
    FileUtils.cp(File.join(__dir__, "isolated_manager.mjs"), probe)
    File.chmod(0o700, probe)
    @document["session_runtime"].merge!("pi" => probe, "path" => [bin, "/usr/bin"])
    @document["gemset"]["gem_home"] = @root
    eyes = Ace::Overseer::Molecules::EyesConfiguration.prepare(root: @project, recipient: "overseer")
    %w[project-overseer lab-overseer].each do |role|
      @document["roles"] << {"id" => role, "instructions" => "wfi://overseer/start"}
      scope = role == "lab-overseer" ? @document["coordinator"] : @document["projects"].first
      scope.merge!("path" => @project, "environment_files" => {role => @role})
      policy = {"root" => @project, "home" => @root, "role" => role, "provider" => "https://provider.invalid",
        "recipient" => "overseer", "captain" => "captain", "hold" => true, "expires_at" => Time.now.to_i + 600}
      write_private(@role, policy)
      environment.with_environment(root: @project, role: role, eyes_config: eyes) do |file, directory, args|
        @directories << directory
        env = JSON.parse(File.read(file)).merge("HERDR_ENV" => "1", "HERDR_PANE_ID" => "pane")
        out, err, status = Open3.capture3(env, "pi", *args, "--session", @auth, chdir: @project, unsetenv_others: true)
        assert status.success?, err
        assert JSON.parse(out)["pid"].positive?
        refute_match(/synthetic-|must-not-leak/, out + err + File.read(file))
      end
      cli = File.expand_path("../../../../.ace-local/sdk/node_modules/@earendil-works/pi-coding-agent/dist/cli.js", __dir__)
      if File.executable?(cli)
        @document["session_runtime"]["pi"] = cli
        FileUtils.cp(File.expand_path("../../../../ace-wake/handbook/extensions/ace-wake/index.js", __dir__), File.join(extensions, "ace-wake"))
        File.write(File.join(extensions, "herdr-agent-state.ts"), <<~JS)
          import {writeSync} from "node:fs"
          export default function(pi) {
            pi.on('session_start', async (_,ctx) => {
              setImmediate(() => {
                writeSync(1,JSON.stringify({active:pi.getActiveTools().sort(),model:ctx.model.id,level:pi.getThinkingLevel()}))
                process.exit(0)
              })
            })
          }
        JS
        environment.with_environment(root: @project, role: role, eyes_config: eyes) do |file, directory, args|
          @directories << directory
          env = JSON.parse(File.read(file)).merge("HERDR_ENV" => "1", "HERDR_PANE_ID" => "pane")
          out, err, status = Open3.capture3(env, "/usr/bin/bwrap", "--unshare-net", "--bind", "/", "/", "--",
            "pi", *args, Ace::Overseer::Atoms::StartContract::FIRST_TURN_PROMPT, chdir: @project, unsetenv_others: true)
          assert status.success? && !out.empty?, err + out
          assert_equal({"active" => %w[ace_eyes ace_manage], "model" => "glm-5.4", "level" => "medium"}, JSON.parse(out))
        end
        @document["session_runtime"]["pi"] = probe
      end
      write_private(@role, policy.merge("recipient" => "other"))
      assert_raises(Ace::Overseer::Error) do
        environment.with_environment(root: @project, role: role, eyes_config: eyes) { flunk }
      end
    end
  end

  def test_advisor_launches_in_both_scopes_without_inheriting_worker_credentials
    @document["roles"] << {"id" => "second-captain", "instructions" => "wfi://coworker/second-captain"}
    %w[/lab/.ace-wt/decision /lab/ace/.ace-wt/decision].each do |root|
      environment.with_environment(root: root, role: "second-captain") do |file, directory, args|
        @directories << directory
        values = JSON.parse(File.read(file))
        out, err, status = Open3.capture3(values, RbConfig.ruby, "-rjson", "-e", "puts JSON.generate(ENV.to_h)", unsetenv_others: true)
        assert status.success?, err
        child = JSON.parse(out)
        assert_equal "installed", child["ACE_TOOLCHAIN"]
        assert_equal ["--model", "test/local"], args
        refute child.key?("FORGEJO_TOKEN")
        refute child.key?("ADMIN_TOKEN")
        assert_equal ["test"], JSON.parse(File.read(File.join(directory, "auth.json"))).keys
      end
    end
  end

  def test_missing_executable_or_unsafe_credential_source_refuses_before_launch
    File.chmod(0o600, @runtime)
    assert_raises(Ace::Overseer::Error) { environment.with_environment(root: "/lab/ace", role: "worker") { flunk "launched" } }
    File.chmod(0o700, @runtime)
    File.chmod(0o644, @auth)
    assert_raises(Ace::Overseer::Error) { environment.with_environment(root: "/lab/ace", role: "worker") { flunk "launched" } }
    File.chmod(0o600, @auth)
    write_private(@role, "ACE_TOOLCHAIN" => "auto")
    assert_raises(Ace::Overseer::Error) { environment.with_environment(root: "/lab/ace", role: "worker") { flunk "launched" } }
  end

  def test_missing_manifest_does_not_use_checkout_runtime
    File.unlink(@manifest)
    assert_raises(Ace::Overseer::Error) do
      environment.with_environment(root: "/lab/ace", role: "worker") { flunk "launched" }
    end
  end

  def test_cleanup_removes_auth_but_keeps_session_evidence
    prepare_managed("worker")
    environment.with_environment(root: @work, assignment: "task", role: "worker") do |_file, directory, _|
      @directories << directory
      File.write(File.join(directory, "transcript.jsonl"), "evidence")
      Ace::Overseer::Molecules::SessionEnvironment.cleanup(directory)
      refute File.exist?(File.join(directory, "auth.json"))
      assert_equal "evidence", File.read(File.join(directory, "transcript.jsonl"))
    end
  end

  def test_cleanup_refuses_arbitrary_same_named_directory
    unrelated = File.join(@root, "ace-session-unrelated")
    Dir.mkdir(unrelated)
    assert_raises(Ace::Overseer::Error) { Ace::Overseer::Molecules::SessionEnvironment.cleanup(unrelated) }
    assert File.directory?(unrelated)
  end

  # --- Project model policy seam (Captain 8zhsjs/8zilvs; 8zi.t.m4v) -----------

  def test_installed_launch_hands_the_resolved_model_to_verify_before_anything_is_created
    prepare_managed("worker")
    seen = nil
    verify = lambda do |provider:, model:|
      seen = [provider, model]
    end
    environment.with_environment(root: @work, assignment: "task", role: "worker", verify: verify) do |_file, directory, args|
      @directories << directory
      assert_equal ["zai", "glm-5.4"], seen
      assert_equal ["--model", "zai/glm-5.4", "--thinking", "medium"], args
      assert_equal "task", JSON.parse(File.read(File.join(directory, "launch.json"))).fetch("assignment")
    end
    assert_equal 1, @directories.size
  end

  def test_a_refusing_verify_leaves_no_credential_directory_or_environment_file
    sessions = -> { Dir.glob(File.join(Dir.tmpdir, "ace-session-*")).sort }
    environments = -> { Dir.glob(File.join(Dir.tmpdir, "ace-environment-*")).sort }
    before = [sessions.call, environments.call]
    yielded = false
    policy = Object.new
    def policy.refuse(provider:, model:)
      raise Ace::LLM::PolicyViolation, "model policy refused #{provider}/#{model}"
    end

    error = assert_raises(Ace::LLM::PolicyViolation) do
      environment.with_environment(root: "/lab/ace/.ace-wt/task", role: "worker", verify: policy.method(:refuse)) do
        yielded = true
      end
    end

    assert_equal "model policy refused test/local", error.message
    refute yielded, "the owner's block never runs for a refused model"
    assert_equal before, [sessions.call, environments.call], "no credential directory, no environment file"
    assert_empty Dir.children(@root) - %w[install.yml auth.json role.json runtime], "nothing written beside the fixtures"
  end

  def test_development_branch_yields_no_model_and_calls_no_verify
    @env["ACE_TOOLCHAIN"] = "auto"
    seen = nil
    environment.with_environment(root: "/lab/ace/.ace-wt/task", role: "worker", verify: ->(provider:, model:) { seen = [provider, model] }) do |_file, directory, args|
      assert_equal [], args
      assert_nil directory
    end

    assert_nil seen, "no model is resolved in the development branch; the launcher supplies the policy model"
  end
end
