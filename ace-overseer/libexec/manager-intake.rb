# frozen_string_literal: true

# Host owner entry only. Never expose this file or its stdin to a model.
require "ace/overseer"
require "ace/overseer/molecules/manager_operations"

begin
  raise unless ENV["ACE_TOOLCHAIN"] == "installed"
  policy = Ace::Overseer::Molecules::ManagerOperations.active_policy!(observe: true)
  manifest = Ace::Lab::Molecules::InstallManifestLoader.load
  role = policy.fetch("role")
  raise unless Ace::Overseer::Molecules::SessionEnvironment::MANAGERS.include?(role)
  entries = role == "lab-overseer" ? [manifest.fetch("coordinator")] : manifest.fetch("projects")
  raise unless entries.one? do |entry|
    entry["path"] == Dir.pwd && entry.dig("environment_files", role) == ENV.fetch("ACE_MANAGER_POLICY")
  end
  request = JSON.parse($stdin.read(8193), allow_duplicate_key: false)
  owner = Ace::Overseer::Molecules::ManagerCommission.new(policy: policy, tasks: Ace::Task::Organisms::TaskManager.new)
  puts JSON.generate(owner.transition(request))
rescue StandardError
  warn "Owner intake refused"
  exit 1
end
