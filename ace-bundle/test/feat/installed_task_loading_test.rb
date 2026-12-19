# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/installed_task_consumer"

class InstalledTaskLoadingTest < AceTestCase
  def test_packaged_task_loading_without_checkout_or_user_registration
    Dir.mktmpdir("ace-task-consumer") do |root|
      @consumer = InstalledTaskConsumer.new(root)
      # A PATH lookup would pick this unrelated version and fail.
      write("bin/ace-task", "#!/bin/sh\nexit 91\n", 0o755)
      tasks = [
        task("8pp.t.001", scope: "_maybe"),
        task("8pp.t.002", scope: "_feature", metadata: "dependencies: [8pp.t.003]"),
        task("8pp.t.003", scope: "_archive/8p/p", metadata: "dependencies: []\nacceptance_dependencies: [8pp.t.999]"),
        task("8pp.t.004"),
        task("8pp.t.004.a", scope: "8pp.t.004-sample", folder: "a-child", metadata: "parent: 8pp.t.004")
      ]
      tasks.each do |id, path|
        assert_equal path, success("ace-nav", "resolve", "task://#{id}").strip
        assert_equal File.read(path), success("ace-bundle", "task://#{id}", "--output", "stdio")
      end

      write(".ace/bundle/presets/extra.md", <<~MD)
        ---
        bundle:
          files: [from-preset.md]
          sections:
            info:
              files: [section.md]
        ---
        Preset introduction
      MD
      write("from-preset.md", "From a preset")
      write("source.md", "Direct source")
      write("section.md", "Section source")
      task("8pp.t.005", metadata: <<~YAML)
        bundle:
          presets: [extra]
          files: [source.md]
          commands: ["printf '%s%s' command- result"]
      YAML
      payload = success("ace-bundle", "task://005", "--output", "stdio")
      ["Body 8pp.t.005", "Preset introduction", "From a preset", "Direct source", "Section source",
        "command-result"].each { |marker| assert_equal 1, payload.scan(marker).size, marker }

      File.unlink(File.join(@consumer.project, "section.md"))
      failure("task://005", /section\.md/)
      failure("task://nonexistent", /nonexistent/)
      task("8pp.t.006", metadata: "bundle: {commands: [\"exit 44\"]}")
      failure("task://006", /exit 44/)
      task("8pp.t.007", metadata: "bundle: {presets: [missing-preset]}")
      failure("task://007", /missing-preset/)
      task("8pq.t.005")
      failure("task://005", /ambiguous/i)
      registration = File.join(@consumer.installed_path("ace-support-nav"), ".ace-defaults/nav/protocols/task.yml")
      File.rename(registration, "#{registration}.disabled")
      failure("task://001", /Failed to resolve protocol/)
      File.rename("#{registration}.disabled", registration)
      File.unlink(File.join(@consumer.gems, "bin", "ace-task"))
      failure("task://001", /ace-task/)
    end
  end

  private

  def task(id, scope: "", folder: "#{id}-sample", metadata: "")
    path = write(File.join(".ace-tasks", scope, folder, "#{id}-sample.s.md"),
      "---\nid: #{id}\nstatus: pending\n#{metadata}\n---\n\n# Body #{id}\n\nKeep this complete.\n")
    [id, path]
  end

  def write(path, content, mode = 0o644)
    absolute = File.join(@consumer.project, path)
    FileUtils.mkdir_p(File.dirname(absolute))
    File.write(absolute, content)
    File.chmod(mode, absolute)
    absolute
  end

  def probe(*args)
    @consumer.run(*args, env: {"PATH" => "#{@consumer.project}/bin:#{File.dirname(RbConfig.ruby)}:/usr/bin:/bin"})
  end

  def success(*args)
    output, status = probe(*args)
    assert status.success?, "#{args.inspect}: #{output}"
    output
  end

  def failure(uri, diagnostic)
    output, status = probe("ace-bundle", uri, "--output", "stdio")
    refute status.success?, output
    assert_match diagnostic, output
  end
end
