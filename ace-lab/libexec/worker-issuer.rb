# frozen_string_literal: true

# Host-only entry point. Run from a fixed, clean, installed wrapper.
begin
  require "ace/lab/auth"
  require "ace/lab/auth/protected_forgejo/host"
  Ace::Lab::Auth::ProtectedForgejo::Host.new.run(ARGV)
rescue StandardError, LoadError
  warn "Worker issuer operation unconfirmed"
  exit 1
end
