# frozen_string_literal: true

require "json"
require "net/http"
require "openssl"
require "timeout"
require "uri"

module Ace::Lab::Auth::ProtectedForgejo
  # The host alone selects the account, HTTPS origin and admin credential.
  # No proxies, redirects, transport retries or logging of HTTP bodies.
  class Admin
    def initialize(origin, account, bearer)
      @url = URI.parse(origin)
      raise Ace::Lab::Auth::Refusal unless origin.match?(%r{\Ahttps://[a-zA-Z0-9.-]+(?::[0-9]+)?\z}) &&
        @url.host && account.match?(/\A[a-zA-Z0-9_-][a-zA-Z0-9_.-]*\z/) &&
        bearer.match?(/\A[a-zA-Z0-9_.-]{16,512}\z/)
      @path = "/api/v1/admin/users/#{account}/tokens"
      @bearer = bearer
    end

    def available!(name)
      raise Ace::Lab::Auth::Error if lookup(name)
    end

    def issue(name, repos)
      targets = repos.map { |r| %w[owner name].zip(r.split("/")).to_h }
      payload = {"name" => name, "scopes" => ["write:repository"], "repositories" => targets}
      issued = request(:post, @path, payload)
      id = issued.fetch("id")
      token = issued.fetch("sha1")
      row = lookup(name)
      raise Ace::Lab::Auth::Error unless id.is_a?(Integer) && id.positive? && row && row["id"] == id &&
        row["scopes"] == payload["scopes"] && row.fetch("repositories").map { |r| r.fetch("full_name") }.sort == repos &&
        token.is_a?(String) && token.match?(/\A[a-zA-Z0-9_.-]{16,4096}\z/)
      [id, token]
    end

    def revoke(name, expected_id)
      row = lookup(name)
      id = row && row["id"]
      raise Ace::Lab::Auth::Error unless id.is_a?(Integer) && id.positive? && (!expected_id || expected_id == id)
      request(:delete, "#{@path}/#{id}")
      raise Ace::Lab::Auth::Error if lookup(name)
      id
    end

    private

    def lookup(name)
      rows = request(:get, "#{@path}?limit=100&page=1")
      raise Ace::Lab::Auth::Error unless rows.is_a?(Array) && request(:get, "#{@path}?limit=100&page=2") == []
      matches = rows.select { |r| r.fetch("name") == name }
      raise Ace::Lab::Auth::Error if matches.length > 1
      matches.first
    end

    def request(method, path, body = nil)
      http = Net::HTTP.new(@url.hostname, @url.port, nil)
      http.use_ssl = true
      http.verify_mode = OpenSSL::SSL::VERIFY_PEER
      http.max_retries = 0
      http.open_timeout = http.read_timeout = http.write_timeout = 4
      req = {get: Net::HTTP::Get, post: Net::HTTP::Post, delete: Net::HTTP::Delete}.fetch(method).new(path)
      req["Authorization"] = "token #{@bearer}"
      req["Content-Type"] = "application/json"
      req.body = JSON.generate(body) if body
      response = http.request(req)
      if method == :delete
        raise Ace::Lab::Auth::Error unless response.code == "204" && response.body.to_s.empty?
        return
      end
      raise Ace::Lab::Auth::Error unless response.code == (method == :post ? "201" : "200")
      JSON.parse(response.body, allow_duplicate_key: false)
    end
  end
end
