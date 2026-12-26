# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/lab/auth"
require "ace/lab/auth/protected_forgejo/host"

class WorkerReportLineageTest < AceOverseerTestCase
  Auth = Ace::Lab::Auth
  Protected = Auth::ProtectedForgejo
  ROOT = File.expand_path("../../../..", __dir__)
  ACTOR = "overseer"

  # Run the actual active manager socket, watch CLI and command.js with
  # absolute-shebang binstubs and a recording report endpoint, without sudo.
  def capture_chain(dir)
    bin = File.join(dir, "bin")
    Dir.mkdir(bin)
    Dir.mkdir(File.join(dir, "sessions"), 0o700)
    File.write(File.join(dir, "eyes.json"), JSON.generate("recipient" => ACTOR, "scope" => "all"))
    File.write(File.join(bin, "ace-watch"), <<~RUBY_CODE, perm: 0o700)
      #!/usr/bin/env /usr/bin/ruby
      $LOAD_PATH.unshift(#{File.join(ROOT, "ace-runtime/lib").inspect})
      load #{File.join(ROOT, "ace-wake/exe/ace-watch").inspect}
    RUBY_CODE
    File.write(File.join(bin, "ace-overseer"), <<~RUBY_CODE, perm: 0o700)
      #!/usr/bin/env /usr/bin/ruby
      require "json"
      case ARGV.first
      when "observe"
        puts JSON.generate(schema: "ace.hitl.observation/v1", events: [], sources: {hitl: {status: "ok"}})
      when "process-reports"
        $LOAD_PATH.unshift(#{File.join(ROOT, "ace-lab/lib").inspect}, #{File.join(ROOT, "ace-runtime/lib").inspect})
        require "ace/lab/auth/protected_forgejo/host"
        caller = Ace::Lab::Auth::ProtectedForgejo::Caller.new({})
        pid = Process.pid
        rows = 4.times.map do
          row = caller.send(:process, pid)
          pid = row[:parent]
          row
        end
        File.write("lineage.json", JSON.generate(rows))
        puts JSON.generate(dry_run: false, outcomes: [])
      else
        abort "unexpected probe"
      end
    RUBY_CODE
    script = File.join(dir, "isolated.mjs")
    # Keep the actual startup report handler. Substitute only the outer
    # entrypoint, Pi and Herdr peers, so no real session or IPC is needed.
    libexec = File.join(ROOT, "ace-overseer/libexec")
    launcher = File.read(File.join(libexec, "isolated.mjs"))
    assert_includes launcher, "report(client,expected,Boolean(policy.worker_lease))"
    source = launcher.split("process.on('uncaughtException'", 2).first.gsub("from './", "from '#{libexec}/")
    # Keep the supervisor intact, with a local readiness peer instead of
    # a running coworker. The protected caller checks the final launcher argv.
    FileUtils.cp(File.join(libexec, "manager.mjs"), dir)
    File.write(File.join(dir, "manager-operation.rb"), <<~'RUBY_CODE')
      require "json"
      abort unless JSON.parse($stdin.read) == {"action" => "ready"}
      print "true"
    RUBY_CODE
    File.write(script, source + <<~JS)
      import {managerServer as serve} from "./manager.mjs"
      import {EventEmitter} from "node:events"
      import assert from "node:assert/strict"
      const original = fs.readFileSync('/proc/self/cmdline')
      const file = reserveSession(process.cwd())
      class Peer extends EventEmitter {
        setTimeout() {}
        pause() {}
        destroy() {}
      }
      const connect = net.connect
      net.connect = () => {
        const peer = new Peer()
        peer.write = input => queueMicrotask(() => peer.emit('data',
          JSON.stringify({id:JSON.parse(input).id,result:true})+'\\n'))
        return peer
      }
      const client = new Peer()
      const answer = new Promise(resolve => client.end = resolve)
      report(client,file,true)
      client.emit('data',JSON.stringify({method:'pane.report_agent_session',id:'herdr:pi:test',
        params:{pane_id:'test',agent:'pi',source:'herdr:pi',seq:1,
          session_start_source:'startup',agent_session_path:file}})+'\\n')
      assert.notEqual(fs.readFileSync('/proc/self/comm','utf8'),'pi\\n')
      assert.equal(JSON.parse(await answer).result,true)
      assert.equal(fs.readFileSync('/proc/self/comm','utf8'),'pi\\n')
      assert.deepEqual(fs.readFileSync('/proc/self/cmdline'),original)
      const target = 'pi:'+path.basename(file).slice(-42,-6)
      const eyes = process.cwd()+'/eyes.json'
      net.connect = connect
      const root = process.cwd()
      const policy = {worker_lease:{},hold:false,recipient:'#{ACTOR}',home:root,expires_at:Date.now()/1000+60}
      const hash = data => createHash('sha256').update(data).digest('hex')
      await serve(root, {root,gems:root,runtime:{path:['/usr/bin','/bin'],herdr:{}},eyes,
        eyesDigest:hash(fs.readFileSync(eyes)),digest:hash(JSON.stringify(policy))},policy,'unused-token',()=>policy)
      for (const args of [['start','--config',eyes],['observe'],['process-reports']]) {
        const input = ['--actor','#{ACTOR}','--target',target,'--json',
          ...(args[0]==='start' ? [] : ['--present']),'eyes',...args]
        const socket = net.connect(root+'/manager')
        socket.write(JSON.stringify({watch:input})+'\\n')
        let response = ''
        for await (const chunk of socket) response += chunk
        assert.equal(JSON.parse(response).schema,'ace.watch.result/v1')
      }
      process.exit(0)
    JS
    env = {"HOME" => dir, "PI_CODING_AGENT_DIR" => dir, "HERDR_PANE_ID" => "test", "PATH" => "#{bin}:/usr/bin:/bin", "LANG" => "C.UTF-8",
      "RUBYLIB" => %w[ace-lab ace-runtime].map { |gem| File.join(ROOT, gem, "lib") }.join(":")}
    _, error, status = Open3.capture3(env, "/usr/bin/node", script, "--model", "zai/glm-5.4",
      unsetenv_others: true, chdir: dir)
    assert status.success?, error
    JSON.parse(File.read(File.join(dir, "lineage.json")), symbolize_names: true)
  end

  def test_installed_report_chain_has_cleanup_only_authority
    skip "installed Linux interpreters required" unless File.directory?("/proc/self") &&
      %w[/usr/bin/node /usr/bin/ruby].all? { |path| File.executable?(path) && File.realpath(path) == path }
    Dir.mktmpdir do |dir|
      rows = capture_chain(dir)
      report, command, watch, manager = rows
      session = JSON.parse(File.read(File.join(dir, "session.json"))).fetch("file")
      policy = {"manager_pid" => manager[:pid], "manager_start" => manager[:start],
        "operation" => File.join(dir, "manager-operation.rb"), "manager_args" => %w[--model zai/glm-5.4],
        "watch" => File.join(dir, "bin/ace-watch"), "recipient" => ACTOR, "watch_target" => "pi:#{File.basename(session)[-42, 36]}",
        "watch_command" => File.join(ROOT, "ace-wake/libexec/ace-watch/command.js")}
      caller = Protected::Caller.new(policy)
      group = manager.fetch(:group)
      ancestry = ->(pid) { rows.find { |r| r[:pid] == pid } || raise(Auth::Refusal) }
      verify = ->(action) { caller.send(:verify_launcher!, report, action, group, Process.uid) }
      Protected::Host.stub(:trusted!, true) do
        caller.stub(:process, ancestry) do
          assert verify.call("status")
          assert verify.call("revoke")
          assert_raises(Auth::Refusal) { verify.call("issue") }
          operation = report.merge(parent: manager[:pid], argv: ["/usr/bin/ruby", policy.fetch("operation")])
          delegate = -> { caller.send(:verify_launcher!, operation, "issue", group, Process.uid) }
          assert delegate.call
          initial = manager.fetch(:argv)
          manager[:argv] = ["pi"] + Array.new(initial.join("\0").bytesize - 2, "")
          assert_raises(Auth::Refusal) { delegate.call }
          assert_raises(Auth::Refusal) { verify.call("revoke") }
          manager[:argv] = initial
          rows.each do |row|
            %i[group uid executable parent].each do |field|
              next if row == manager && field == :parent
              original = row[field]
              row[field] = "foreign"
              assert_raises(Auth::Refusal) { verify.call("status") }
              row[field] = original
            end
            row[:argv].each_index do |i|
              original = row[:argv][i]
              row[:argv][i] = "other"
              assert_raises(Auth::Refusal) { verify.call("revoke") }
              row[:argv][i] = original
            end
            row[:argv] << ""
            assert_raises(Auth::Refusal) { verify.call("status") }
            row[:argv].pop
          end
          watch[:argv] << "--changes-only"
          assert_raises(Auth::Refusal) { verify.call("revoke") }
          watch[:argv].pop
          watch[:argv].delete("--present")
          assert verify.call("revoke")
          assert_raises(Auth::Refusal) { caller.send(:verify_launcher!, watch, "status", group, Process.uid) }
          command[:parent] = manager[:pid]
          assert_raises(Auth::Refusal) { verify.call("status") }
          command[:parent] = watch[:pid]
          manager[:start] += 1
          assert_raises(Auth::Refusal) { delegate.call }
          assert_raises(Auth::Refusal) { verify.call("revoke") }
        end
      end
    end
  end
end
