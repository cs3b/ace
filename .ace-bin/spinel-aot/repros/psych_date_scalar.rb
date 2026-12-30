require "yaml"
require "date"

# A timestamp scalar whose class the load permits: Psych answers a Date and
# a Time; the psych package raises NotImplementedError for both.
[
  ["d: 2025-01-06\n", [Date]],
  ["d: 2025-01-06\n", [Date, Time]],
  ["t: 2025-01-06 10:00:00 UTC\n", [Date, Time]],
  ["t: 2025-01-06T10:00:00+02:00\n", [Time]],
  ["d: 2025-01-06\n", []]
].each do |text, permitted|
  begin
    value = Psych.safe_load(text, permitted_classes: permitted, aliases: true)
    puts "#{text.inspect} #{permitted.inspect}: #{value.transform_values { |v| [v.class.name, v.to_s] }.inspect}"
  rescue StandardError => e
    puts "#{text.inspect} #{permitted.inspect}: #{e.class}: #{e.message}"
  end
end
