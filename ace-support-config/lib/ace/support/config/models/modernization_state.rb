# frozen_string_literal: true

require "fileutils"
require "tempfile"
require "yaml"
require_relative "modernization_order"

module Ace
  module Support
    module Config
      module Models
        # A receipt means the project considered the advice, regardless of its decision.
        class ModernizationState
          def initialize(catalog, root)
            @catalog = catalog
            @path = File.join(root, ".ace/config/modernization.yml")
          end

          def pending
            packages = read
            rows = @catalog.documents.values.reject { |doc| seen?(packages, doc) }
            ModernizationOrder.sort(rows, @catalog.documents)
          end

          def status
            packages = read
            @catalog.packages.map do |name, spec|
              row = packages.fetch(name, {})
              {gem: name, installed: spec.version.to_s, previous: row["previous"], modernized: row["modernized"]}
            end
          end

          def mark(id, revision)
            doc = @catalog.fetch(id)
            raise Error, "Revision changed. Read #{id} revision #{doc[:revision]} first." unless revision == doc[:revision]

            update do |packages|
              next if seen?(packages, doc)

              row = packages[doc[:gem]] ||= {}
              (row["reviewed"] ||= {})[id] = revision
              advance(packages, doc[:gem])
            end
          end

          # Also account for version changes without new advice. Never mark unread documents.
          def finish
            update { |packages| @catalog.packages.each_key { |name| advance(packages, name) } }
          end

          private

          def seen?(packages, doc)
            (packages.dig(doc[:gem], "reviewed", doc[:id]) || 0) >= doc[:revision]
          end

          def advance(packages, name)
            return unless @catalog.complete?(name)
            return if @catalog.documents.values.any? { |doc| doc[:gem] == name && !seen?(packages, doc) }

            row = packages[name] ||= {}
            current = @catalog.packages.fetch(name).version.to_s
            return if row["modernized"] == current

            row["previous"] = row["modernized"]
            row["modernized"] = current
          end

          def read
            return {} unless File.exist?(@path)

            state = YAML.safe_load_file(@path)
            packages = state["packages"] if state.is_a?(Hash) && state["schema_version"] == 1
            return packages if packages.is_a?(Hash) && packages.values.all? { |row| valid_row?(row) }

            raise Error, "Invalid modernization state at #{@path}"
          end

          def valid_row?(row)
            return false unless row.is_a?(Hash)
            reviewed = row.fetch("reviewed", {})
            reviewed.is_a?(Hash) && reviewed.values.all? { |v| v.is_a?(Integer) && v.positive? }
          end

          def update
            directory = File.dirname(@path)
            FileUtils.mkdir_p(directory)
            File.open(directory) do |lock|
              lock.flock(File::LOCK_EX)
              packages = read
              before = packages.to_yaml
              yield packages
              return false if packages.to_yaml == before

              Tempfile.create("modernization", directory) do |tmp|
                tmp.write(YAML.dump({"schema_version" => 1, "packages" => packages.sort.to_h}))
                tmp.close
                File.rename(tmp.path, @path)
              end
              true
            end
          end
        end
      end
    end
  end
end
