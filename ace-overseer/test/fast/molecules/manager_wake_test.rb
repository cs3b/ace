# frozen_string_literal: true

require_relative "../../test_helper"
require "socket"
require "timeout"

class ManagerWakeTest < AceOverseerTestCase
  ROOT = File.expand_path("../../../..", __dir__)
  TARGET = "pi:aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"

  def setup
    super
    @root = Dir.mktmpdir("manager-wake")
    Dir.mkdir("#{@root}/bin")
    File.write("#{@root}/bin/ace-watch", <<~RUBY, perm: 0o700)
      #!#{RbConfig.ruby}
      ENV["RUBYLIB"] = #{File.join(ROOT, "ace-runtime/lib").inspect}
      $LOAD_PATH.unshift(ENV["RUBYLIB"])
      load #{File.join(ROOT, "ace-wake/exe/ace-watch").inspect}
    RUBY
    File.write("#{@root}/bin/ace-overseer", <<~RUBY, perm: 0o700)
      #!#{RbConfig.ruby}
      abort unless ARGV.first == "observe"
      puts File.read("observation.json")
    RUBY
    File.write("#{@root}/eyes.json", JSON.generate(intervalSeconds: 1, maxObservationsPerHour: 3600))
  end

  def teardown
    FileUtils.remove_entry(@root)
    super
  end

  def manager(hold:, lease: false, launcher: File.join(ROOT, "ace-overseer/libexec/manager.mjs"))
    script = <<~JS
      import {managerServer} from #{launcher.to_json}
      import {createHash} from "node:crypto"
      import fs from "node:fs"
      const root=process.cwd(), eyes=root+'/eyes.json'
      const policy={worker_lease:#{lease ? "{}" : "null"},hold:#{hold},recipient:'self',home:root,expires_at:Date.now()/1000+60}
      const hash=data=>createHash("sha256").update(data).digest("hex")
      const runtime={path:process.env.PATH.split(':'),herdr:{}}
      await managerServer(root,{root,gems:root,runtime,eyes,eyesDigest:hash(fs.readFileSync(eyes)),
        digest:hash(JSON.stringify(policy))},policy,'unused-token',()=>policy)
      console.log("ready")
      process.stdin.on("end",()=>process.exit(0)).resume()
    JS
    Open3.popen3("node", "--input-type=module", "-e", script, chdir: @root) do |stdin, stdout, stderr, process|
      assert_equal "ready\n", stdout.gets, "manager failed to start"
      yield process.pid
    ensure
      stdin.close
      assert process.value.success?, stderr.read
      FileUtils.rm_f("#{@root}/manager")
    end
  end

  def request(*args)
    UNIXSocket.open("#{@root}/manager") do |socket|
      socket.puts JSON.generate(watch: ["--actor", "self", "--target", @target || TARGET, "--json", *args])
      return yield socket if block_given?
      JSON.parse(socket.gets)
    end
  end

  def state
    JSON.parse(File.read("#{@root}/.ace-local/wake/self/state.json"))
  end

  def observe(*events)
    File.write("#{@root}/next", JSON.generate(schema: "ace.hitl.observation/v1", events: events,
      sources: {tasks: {status: "ok"}}))
    File.rename("#{@root}/next", "#{@root}/observation.json")
  end

  def test_numbered_eyes_ref_survives_manager_relay_and_only_acks_presented_revision
    # Substitute only the readiness peer. Keep the manager socket, CLI and Eyes real.
    launcher = File.join(@root, "manager.mjs")
    FileUtils.cp(File.join(ROOT, "ace-overseer/libexec/manager.mjs"), launcher)
    File.write(File.join(@root, "manager-operation.rb"), <<~'RUBY')
      require "json"
      abort unless JSON.parse($stdin.read) == {"action" => "ready"}
      print "true"
    RUBY
    executor = {id: "a" * 64, key: "a" * 64, revision: "b" * 64, type: "executor", path: "/project/ace-t.vj3"}
    worktree = executor.merge(id: "c" * 64, key: "c" * 64, revision: "d" * 64, type: "worktree")
    observe(executor, worktree)
    manager(hold: false, launcher: launcher) do
      request("eyes", "start", "--config", "#{@root}/eyes.json")
      ref = state.dig("eyes", "pending", worktree[:key], "ref")
      assert_equal "ace-t.vj3#2", ref
      view = request("--present", "eyes", "status", ref)
      assert_includes view.fetch("text"), ref
      assert_equal [[worktree[:key], worktree[:revision]]], state.dig("targets", TARGET, "presented")

      observe(executor, worktree.merge(revision: "e" * 64))
      request("eyes", "observe")
      stale = request("--present", "eyes", "ack", "worktree:#{ref}")
      assert_includes stale.fetch("text"), "newer revision remains pending"
      assert_equal worktree[:revision], state.dig("eyes", "acknowledged", worktree[:key])
      assert_equal "e" * 64, state.dig("eyes", "pending", worktree[:key], "revision")

      request("--present", "eyes", "status", ref)
      assert_equal "acknowledged #{ref}", request("--present", "eyes", "ack", ref).fetch("text")
      assert_equal [executor[:key]], state.dig("eyes", "pending").keys
      assert_equal "e" * 64, state.dig("eyes", "acknowledged", worktree[:key])
    end
  end

  def test_active_lease_restarts_quietly_and_delivers_the_changed_owner_once
    backlog = Array.new(138) do |index|
      {key: "%064x" % index, revision: "a" * 64, id: "old#{index}", type: "report"}
    end
    owner = {key: "b" * 64, revision: "c" * 64, id: "owner", source_id: "8yf.t.imq", type: "overseer-task"}
    observe(*backlog, owner)
    manager(hold: true, lease: true) do
      request("eyes", "start", "--config", "#{@root}/eyes.json")
      request("delivery", "ready", "--pid", "123")
      assert_empty request("eyes", "observe").fetch("events")
    end
    prior = state
    @target = TARGET.tr("a", "b")
    manager(hold: false, lease: true) do
      request("state", "import")
      request("delivery", "busy", "--pid", "123")
      request("eyes", "start", "--config", "#{@root}/eyes.json")
      request("run", "--attached") do |runner|
        request("delivery", "settle-busy")
        request("delivery", "ready", "--pid", "123")
        Timeout.timeout(8) do
          count = state.dig("eyes", "window", "count")
          sleep 0.02 until state.dig("eyes", "window", "count") > count
        end
        snapshot = state
        refute IO.select([runner], nil, nil, 0)
        assert_equal prior.dig("eyes", "pending"), snapshot.dig("eyes", "pending")
        assert_equal prior.dig("targets", TARGET), snapshot.dig("targets", TARGET)
        assert_empty snapshot.dig("targets", @target, "sent")
        assert_empty snapshot.dig("targets", @target, "presented")
        assert_equal 0, snapshot.dig("eyes", "window", "wakes")
        observe(*backlog, owner.merge(revision: "d" * 64, commission_active: true))
        event = JSON.parse(Timeout.timeout(8) { runner.gets }).fetch("events").fetch(0)
        assert_includes event["text"], "overseer-task 8yf.t.imq"
        refute_includes event["text"], "more pending"
        refute_includes event["text"], "report old"
        request("delivery", "confirm", event.fetch("id"))
        request("delivery", "settle")
        assert_empty request("eyes", "observe").fetch("events")
        assert_equal 1, state.dig("eyes", "window", "wakes")
        assert_equal 139, state.dig("eyes", "pending").size
        assert_empty state.dig("eyes", "acknowledged")
        assert_equal [[owner[:key], "d" * 64]], state.dig("targets", @target, "presented")
      end
      Timeout.timeout(5) { sleep 0.02 while state["runner"] }
    end
  end

  def test_hold_keeps_live_observation_and_defers_existing_and_late_work_until_active_launch
    first = {key: "a" * 64, revision: "b" * 64, id: "one", source_id: "one", type: "task"}
    late = first.merge(key: "c" * 64, id: "two", source_id: "two")
    observe(first)
    manager(hold: true) do |pid|
      request("delivery", "busy", "--pid", "123")
      request("eyes", "start", "--config", "#{@root}/eyes.json")
      request("run", "--attached") do |runner|
        request("delivery", "settle", "d" * 64)
        request("delivery", "ready", "--pid", "123")
        assert_empty request("eyes", "observe").fetch("events")
        observe(first, late)
        Timeout.timeout(10) do
          sleep 0.02 until state.dig("eyes", "pending").size == 2
          observed = state.dig("observerEvidence", "observedAt")
          sleep 0.02 until state.dig("observerEvidence", "observedAt") > observed
        end
        refute IO.select([runner], nil, nil, 0)
        snapshot = state
        assert snapshot["runner"]
        assert_equal "ok", snapshot.dig("observerEvidence", "sources", "tasks", "status")
        assert_equal 0, snapshot.dig("eyes", "window", "wakes")
        target = snapshot.fetch("targets").fetch(TARGET)
        assert_equal pid, target.dig("process", "pid")
        assert target["ready"]
        assert_equal "accepted", target["status"]
        refute target["attempt"]
        assert_empty target["sent"]
        assert_empty target["presented"]
        assert_equal "settled", request("delivery", "receipt", "d" * 64)["text"]
      end
      Timeout.timeout(5) { sleep 0.02 while state["runner"] }
    end
    manager(hold: false) do
      request("delivery", "ready", "--pid", "123")
      request("run", "--attached") do |runner|
        event = JSON.parse(Timeout.timeout(6) { runner.gets }).fetch("events").fetch(0)
        assert_includes event["text"], "task one"
        assert_includes event["text"], "task two"
        request("delivery", "confirm", event.fetch("id"))
        request("delivery", "settle")
        assert_empty request("eyes", "observe").fetch("events")
        assert_equal 1, state.dig("eyes", "window", "wakes")
      end
      Timeout.timeout(5) { sleep 0.02 while state["runner"] }
    end
  end
end
