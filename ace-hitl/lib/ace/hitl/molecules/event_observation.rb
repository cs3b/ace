# frozen_string_literal: true
require "digest"
require "json"
require_relative "../atoms/hitl_event_text"

module Ace
  module Hitl
    module Molecules
      # Read-only semantic projection. No private text is emitted; delivery
      # timestamps, filesystem metadata and observer acknowledgements are not
      # decision changes. Canonical HITL remains the only event owner.
      class EventObservation
        def initialize(manager: Organisms::HitlManager.new)
          @manager = manager
        end

        def call(scope: "current", limit: 500, owner: nil, in_folder: "next")
          events = incoming_events(scope: scope, limit: limit, owner: owner, in_folder: in_folder)
          rows = events.map do |event|
            row = observation_row(event)
            # Let a local report consumer check the same allocation as the
            # inbox without publishing the role or re-reading a mutable event.
            yield row.fetch("key"), event.metadata["role"] if block_given? && event.type == "report"
            row
          end
          {"schema" => "ace.hitl.observation/v1", "events" => rows.sort_by { |row| row["key"] }}
        end

        # Project the same immutable event read by the report consumer.
        def self.identity(event)
          semantic = [event.id, event.type, event.status, event.result, event.kind,
            event.title, event.content, event.answer, event.questions,
            Array(event.tags).sort, canonical(event.recipient), canonical(event.reply_to),
            event.metadata.values_at("task", "assignment", "role", "step", "step_name", "resume_instructions")]
          {"key" => Digest::SHA256.hexdigest(event.file_path.to_s),
           "revision" => Digest::SHA256.hexdigest(JSON.generate(canonical(semantic)))}
        end

        def project(event)
          self.class.identity(event).merge("id" => event.id, "type" => event.type,
            "status" => event.status, "result" => event.result,
            "task" => event.metadata["task"], "assignment" => event.metadata["assignment"],
            "recipient" => event.recipient)
        end

        def self.terminal_token(row)
          Digest::SHA256.hexdigest("#{row.fetch("key")}:#{row.fetch("revision")}")
        end

        # Shared read boundary for observation and report consumers. Preserve
        # strict enumeration and recipient ownership in both paths.
        def incoming_events(scope: "current", limit: 500, owner: nil, in_folder: "next")
          raise ArgumentError, "invalid observation limit" unless (1..2000).cover?(limit)
          raise ArgumentError, "invalid observation folder" unless %w[next all].include?(in_folder)
          events = @manager.list(in_folder: in_folder, scope: scope, limit: limit, strict: true)
          raise ArgumentError, "observation exceeds configured event budget" if events.size > limit
          address = owner && Molecules::HitlAddressResolver.new(config: @manager.config).resolve(owner)
          events = events.select { |event| incoming?(event, address) } if address
          events
        end

        private

        def observation_row(event)
          row = project(event)
          # Terminal transport metadata never contributes to semantic change.
          # Rebuild from the current revision, including fields absent from
          # rendered text. The digest never exposes that text to observation.
          # A busy target may observe this row before the sender writes its
          # first route outcome. Its later settlement must match that view.
          if event.recipient&.key?("panel") && !event.metadata["secret"]
            token = self.class.terminal_token(row)
            row["terminal_receipt"] = Digest::SHA256.hexdigest("#{token}:#{Atoms::HitlEventText.call(event)}")
          end
          row
        end

        # Questions created locally are outbound until actually answered. A
        # worker's reply belongs to that worker, not every linked-worktree actor.
        # Native instructions have no recipient; their explicit import root owns them.
        def incoming?(event, address)
          local = File.expand_path(event.file_path).start_with?(File.expand_path(@manager.root_dir) + File::SEPARATOR)
          return local if Array(event.tags).include?("hermes-instruction")
          if event.question? && event.answered?
            return local && event.reply_to &&
              event.reply_to["machine"] == @manager.config.dig("hitl", "machine") &&
              File.expand_path(event.reply_to["folder"].to_s) == File.expand_path(@manager.root_dir)
          end
          recipient = event.recipient
          recipient && address.all? { |key, value| recipient[key] == value }
        end

        private_class_method def self.canonical(value)
          case value
          when Hash then value.sort.to_h.transform_values { |item| canonical(item) }
          when Array then value.map { |item| canonical(item) }
          else value
          end
        end
      end
    end
  end
end
