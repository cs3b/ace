# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/lab/auth"
require "ace/lab/auth/protected_forgejo/host"

class WorkerReportLineageTest < AceOverseerTestCase
  Auth = Ace::Lab::Auth
  Protected = Auth::ProtectedForgejo
  ROOT = File.expand_path("../../../..", __dir__)
  TARGET = "pi:aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
  ACTOR = "overseer"

  # Run the actual manager argument filter, watch CLI and command.js with
  # absolute-shebang binstubs and a recording report endpoint, without sudo.
  def capture_chain(dir)
    bin = File.join(dir, "bin")
    Dir.mkdir(bin)
    File.write(File.join(dir, "eyes.json"), JSON.generate("recipient" => ACTOR, "scope" => "all"))
    File.write(File.join(bin, "ace-watch"), <<~RUBY_CODE, perm: 0o700)
      #!/usr/bin/env /usr/bin/ruby
      load #{File.join(ROOT, "ace-wake/exe/ace-watch").inspect}
    RUBY_CODE
    File.write(File.join(bin, "ace-overseer"), <<~'RUBY_CODE', perm: 0o700)
      #!/usr/bin/env /usr/bin/ruby
      require "json"
      case ARGV.first
      when "observe"
        puts JSON.generate(schema: "ace.hitl.observation/v1", events: [], sources: {hitl: {status: "ok"}})
      when "process-reports"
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
    File.write(script, <<~JS)
      import {wakeCommand} from #{File.join(ROOT, "ace-overseer/libexec/manager.mjs").to_json}
      import {spawnSync} from "node:child_process"
      const eyes = process.cwd()+'/eyes.json'
      for (const args of [['start','--config',eyes],['observe'],['process-reports']]) {
        const input = ['--actor','#{ACTOR}','--target','#{TARGET}','--json',
          ...(args[0]==='start' ? [] : ['--present']),'eyes',...args]
        const command = wakeCommand(input,'#{ACTOR}',eyes,'#{TARGET}')
        const r = spawnSync(process.cwd()+'/bin/ace-watch',command.argv,{encoding:'utf8'})
        if (r.status!==0) throw new Error(r.stderr || r.stdout)
      }
    JS
    env = {"HOME" => dir, "PATH" => "#{bin}:/usr/bin:/bin", "LANG" => "C.UTF-8",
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
      policy = {"manager_pid" => manager[:pid], "manager_start" => manager[:start],
        "operation" => File.join(dir, "manager-operation.rb"), "manager_args" => %w[--model zai/glm-5.4],
        "watch" => File.join(dir, "bin/ace-watch"), "recipient" => ACTOR, "watch_target" => TARGET,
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
          watch[:argv].delete("--present")
          assert verify.call("revoke")
          assert_raises(Auth::Refusal) { caller.send(:verify_launcher!, watch, "status", group, Process.uid) }
          command[:parent] = manager[:pid]
          assert_raises(Auth::Refusal) { verify.call("status") }
          command[:parent] = watch[:pid]
          manager[:start] += 1
          assert_raises(Auth::Refusal) { verify.call("revoke") }
        end
      end
    end
  end
end
