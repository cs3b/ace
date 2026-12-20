# frozen_string_literal: true

require "tsort"

module Ace
  module Support
    module Config
      module Models
        # Only unread suggestions participate. Collapse cycles before choosing the
        # oldest available suggestion so downstream topics still follow the cycle.
        class ModernizationOrder
          def self.sort(pending, documents)
            rows = pending.sort_by { |doc| [doc[:b36ts].to_s, doc[:id]] }
            ids = rows.map { |doc| doc[:id] }
            edges = ids.to_h do |id|
              after = documents.fetch(id).fetch(:after, [])
              (after - documents.keys).each { |ref| warn "#{id}: missing predecessor #{ref}" }
              [id, after & ids]
            end

            components = TSort.strongly_connected_components(ids.method(:each), ->(id, &block) { edges[id].each(&block) })
            groups = components.map { |group| ids & group }.sort_by { |group| ids.index(group.first) }
            ordered = []
            until groups.empty?
              ready = groups.find { |group| group.all? { |id| (edges[id] - group - ordered).empty? } }
              warn "Suggestion cycle: #{ready.join(", ")}" if ready.size > 1 || edges[ready.first].include?(ready.first)
              ordered.concat(ready)
              groups.delete(ready)
            end
            documents.values_at(*ordered)
          end
        end
      end
    end
  end
end
