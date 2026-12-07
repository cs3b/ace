# frozen_string_literal: true

# Run 5: ace-config compiled entry. Mirrors ace-support-config/exe/ace-config.
# ace-config uses optparse directly and does not go through ace-support-cli,
# so nothing else is needed here.

SPINEL = true

require_relative "shims/yaml"
require_relative "shims/compact_date"
require_relative "shims/date"
require_relative "shims/rubygems"

require "ace/support/config"
require "ace/support/config/cli"

begin
  Ace::Support::Config::CLI.start(ARGV)
rescue SystemExit => e
  exit(e.status)
end
