# frozen_string_literal: true

require "ace/overseer"
require "ace/overseer/molecules/manager_operations"

begin
  request = JSON.parse($stdin.read(8193), allow_duplicate_key: false)
  policy = Ace::Overseer::Molecules::ManagerOperations.active_policy!(observe: %w[intake read question report].include?(request["action"]))
  result = if request == {"action" => "ready"}
    Ace::Overseer::Molecules::CoworkerLauncher.new.ready!
  else
    Ace::Overseer::Molecules::ManagerOperations.new(policy: policy).call(request)
  end
  $stdout.write(JSON.generate(result))
rescue StandardError
  exit 1
end
