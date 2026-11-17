# frozen_string_literal: true

require_relative "../../test_helper"

# Regression tests for the worktree event-root creation defect
# (8yf.t.3m3): HitlManager.ensure_root_dir used to create fresh HITL
# event roots with the umask-default mode (0755 under the standard
# umask), leaving new-worktree event roots world-traversable. Fresh
# roots must be PRIVATE 0700 at creation time — umask-proof, pinned by
# an explicit chmod; roots that already exist must stay untouched (no
# recursion, no mode flips).
class HitlManagerRootDirTest < AceHitlTestCase
  def test_fresh_root_is_created_private_0700
    with_hitl_dir do |tmpdir|
      root = File.join(tmpdir, "missing-parents", "hitl")
      manager = Ace::Hitl::Organisms::HitlManager.new(root_dir: root, config: {"hitl" => {"root_dir" => root}})

      old_umask = File.umask(0o000)
      begin
        manager.create("Work done",
          type: "report",
          result: "success",
          body: ["Implemented the thing"])
      ensure
        File.umask(old_umask)
      end

      assert Dir.exist?(root), "ensure_root_dir created the event root"
      assert_equal 0o700, File.stat(root).mode & 0o777,
        "a fresh event root is created PRIVATE 0700 at creation time"
      assert_equal 0o700, File.stat(File.dirname(root)).mode & 0o777,
        "intermediate parents created by mkdir_p get the pinned mode too"
    end
  end

  def test_fresh_root_is_private_under_restrictive_umask
    with_hitl_dir do |tmpdir|
      root = File.join(tmpdir, "hitl")
      manager = Ace::Hitl::Organisms::HitlManager.new(root_dir: root, config: {"hitl" => {"root_dir" => root}})

      old_umask = File.umask(0o777)
      begin
        manager.send(:ensure_root_dir)
      ensure
        File.umask(old_umask)
      end

      assert_equal 0o700, File.stat(root).mode & 0o777,
        "the pinned 0700 mode is umask-proof (explicit chmod, not umask luck)"
    end
  end

  def test_fresh_root_is_private_under_permissive_umask_without_create
    with_hitl_dir do |tmpdir|
      root = File.join(tmpdir, "hitl")
      manager = Ace::Hitl::Organisms::HitlManager.new(root_dir: root, config: {"hitl" => {"root_dir" => root}})

      old_umask = File.umask(0o000)
      begin
        manager.send(:ensure_root_dir)
      ensure
        File.umask(old_umask)
      end

      assert_equal 0o700, File.stat(root).mode & 0o777,
        "creation is mode-0700 by construction, not by umask luck"
    end
  end

  def test_existing_private_root_is_untouched
    with_hitl_dir do |tmpdir|
      root = File.join(tmpdir, "hitl")
      FileUtils.mkdir_p(root)
      File.chmod(0o700, root)
      create_hitl_fixture(root, id: "abc001", slug: "existing-case")
      before = Dir[File.join(root, "abc001-*", "**", "*")].sort

      manager = Ace::Hitl::Organisms::HitlManager.new(root_dir: root, config: {"hitl" => {"root_dir" => root}})
      manager.create("Which DB?", type: "question", questions: ["Postgres?"])

      assert_equal 0o700, File.stat(root).mode & 0o777,
        "an already-private root keeps its mode (no mode flips)"
      assert_equal before, Dir[File.join(root, "abc001-*", "**", "*")].sort,
        "existing case content is unchanged (no recursion, no content changes)"
    end
  end
end
