# frozen_string_literal: true

require "open3"
require "json"
require_relative "../credential_handoff"
require_relative "socket_transport"

module Ace::Lab::Auth
  module ProtectedForgejo
    EVIDENCE = "forgejo-delete-204-v1"
    PROTOCOL = "forgejo-owner-v1"

    # No issuer configuration, token or caller-selectable command in argv.
    # Only the trusted worker launcher receives the short-lived handoff.
    class Client
      ENTRY = "/etc/lab/ace-lab/worker-issuer/operation"
      attr_reader :config, :endpoint

      def initialize(config, profile)
        @config, @profile = config, profile
        row = config.fetch("profiles").fetch(profile)
        issuer = row.fetch("issuer")
        deny unless issuer["mode"] == PROTOCOL
        @endpoint = if issuer.keys.sort == %w[account mode url]
          ENTRY
        elsif issuer.keys.sort == %w[account mode transport url] && issuer["transport"] == SocketTransport::NAME
          SocketTransport::PATH
        else
          deny
        end
        @identity = {"profile" => profile, "principal" => Etc.getpwuid.name,
          "origin" => issuer.fetch("url"), "account" => issuer.fetch("account"),
          "repos" => row.fetch("repos").sort, "ttl_minutes" => row.fetch("ttl_minutes")}
        @handoff = CredentialHandoff.new(config.fetch("credentials_dir"), recipient: @identity["principal"])
      end

      def revocation_evidence(profile_name:)
        deny unless profile_name == @profile
        EVIDENCE
      end

      def status(lease_id: nil)
        rows = call("status").fetch("records")
        deny unless rows.is_a?(Array)
        rows.each do |row|
          @handoff.clear(row.fetch("id")) if row["state"] == "revoked" && row.dig("cleanup", "evidence") == EVIDENCE
        end
        return rows unless lease_id
        rows.find { |r| r["id"] == lease_id } || deny
      end

      def request(profile_name:, role:, task:, assignment:, repos:, ttl_minutes:, commission:)
        deny unless profile_name == @profile && role == "worker" && repos == @identity["repos"] &&
          ttl_minutes == @identity["ttl_minutes"]
        response = call("issue", "task" => task, "assignment" => assignment, "commission" => commission)
        row = response.fetch("record")
        deny unless row.values_at("profile", "task", "assignment", "role", "principal", "repos") ==
          [@profile, task, assignment, role, @identity["principal"], repos] &&
          row["live"] == true && Time.iso8601(row["use_until"]) > Time.now
        id = row.fetch("id")
        if response.key?("token")
          @handoff.deliver(id, response.fetch("token"))
        else
          # Never reissue or replay a secret to repair a lost response.
          deny unless File.file?(@handoff.path(id))
        end
        row
      end

      def revoke(lease_id:)
        row = call("revoke", "id" => lease_id).fetch("record")
        deny unless row["id"] == lease_id && row["state"] == "revoked" &&
          row.dig("cleanup", "evidence") == EVIDENCE && row.dig("cleanup", "result") == "revoked"
        @handoff.clear(lease_id)
        :revoked
      end

      private

      def call(action, fields = {})
        input = JSON.generate(@identity.merge(fields, "action" => action, "protocol" => PROTOCOL))
        deny if input.bytesize > SocketTransport::MAX_REQUEST
        raw = @endpoint == ENTRY ? sudo_request(input) : SocketTransport.request(input)
        JSON.parse(raw, allow_duplicate_key: false)
      rescue StandardError
        deny
      end

      def sudo_request(input)
        raw, _, status = Open3.capture3({"PATH" => "/usr/bin:/bin", "LANG" => "C.UTF-8"},
          "/usr/bin/sudo", "-n", "--", ENTRY, unsetenv_others: true, chdir: "/", stdin_data: input)
        deny unless status.success?
        raw
      end

      def deny
        raise Refusal, "protected Forgejo owner unavailable or request refused", cause: nil
      end
    end
  end
end
