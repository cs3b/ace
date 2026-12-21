# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)

# Coverage is a development-mode convenience (root Gemfile). The installed
# toolchain's gem closure ships no simplecov, and the package suite must run
# there (ACE_TOOLCHAIN=installed, ace-test); absence is not a load failure.
begin
  require "simplecov"
  SimpleCov.start
rescue LoadError
  # no coverage outside the development bundle
end

require "ace/llm"
require "ace/test_support"

# Base test case for ace-llm tests
class AceLlmTestCase < AceTestCase
  # Additional helper methods specific to ace-llm can be added here
end
