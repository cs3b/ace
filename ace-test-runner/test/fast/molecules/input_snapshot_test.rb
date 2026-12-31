# frozen_string_literal: true

require_relative "../../test_helper"
require "ace/test_runner/molecules/input_snapshot"
require "tmpdir"

class InputSnapshotTest < Minitest::Test
  def with_checkout
    Dir.mktmpdir do |tmp|
      root = File.realpath(tmp)
      Dir.chdir(root) do
        FileUtils.mkdir_p(%w[app/first app/second sibling])
        File.write(".gitignore", "ignored/\n")
        %w[app/first app/second sibling].each { |dir| File.write("#{dir}/value", "same") }
        assert system("git", "init", "--quiet")
        assert system("git", "add", ".")
        yield root
      end
    end
  end

  def fingerprint(root, scope = root)
    package = {"name" => "example", "path" => scope}
    snapshot = Ace::TestRunner::Molecules::InputSnapshot.new(root, [package])
    policy = Ace::TestRunner::Models::EnvironmentPolicy.from_config({})
    snapshot.fingerprint(package, {"target" => "protected-application"}, policy)
  end

  def point_at(target)
    File.unlink("app/link") if File.symlink?("app/link")
    File.symlink(target, "app/link")
  end

  def test_directory_link_and_its_contents_are_both_inputs
    with_checkout do |root|
      point_at("first")
      assert system("git", "add", "app/link")
      original = fingerprint(root)
      refute_nil original
      assert_equal original, fingerprint(root)
      point_at("./first")
      refute_equal original, fingerprint(root)
      point_at("second")
      moved = fingerprint(root)
      refute_nil moved
      refute_equal original, moved
      File.write("app/second/value", "changed")
      refute_equal moved, fingerprint(root)
    end
  end

  def test_only_accepts_directories_covered_by_this_selection
    with_checkout do |root|
      point_at("../sibling")
      refute_nil fingerprint(root)
      assert_nil fingerprint(root, File.join(root, "app"))
      FileUtils.mkdir_p("app/ignored")
      File.write("app/ignored/secret", "omitted")
      point_at("ignored")
      assert_nil fingerprint(root)
      point_at("../..")
      assert_nil fingerprint(root)
      point_at(".")
      assert_nil fingerprint(root)
      point_at("link")
      assert_nil fingerprint(root)
    end
  end

  def test_missing_local_link_is_distinct_from_a_missing_input
    with_checkout do |root|
      point_at("not-generated")
      assert system("git", "add", "app/link")
      original = fingerprint(root)
      refute_nil original
      point_at("another-missing-target")
      refute_equal original, fingerprint(root)
      point_at("../../absent")
      assert_nil fingerprint(root)
      File.unlink("app/link")
      refute_equal original, fingerprint(root)
    end
  end

  def test_file_link_keeps_its_identity_even_when_the_bytes_match
    with_checkout do |root|
      point_at("first/value")
      original = fingerprint(root)
      refute_nil original
      point_at("second/value")
      moved = fingerprint(root)
      refute_nil moved
      refute_equal original, moved
      point_at(File.realpath(__FILE__))
      assert_nil fingerprint(root)
    end
  end
end
