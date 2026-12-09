`Psych.safe_load` raises `NotImplementedError` for a timestamp scalar whose class the load permits; Psych answers a `Date` or a `Time`. The package's header names this as not here ("building such an object once the load permits its class (a Date or Time included)"). Since `packages/date` now ships -- ruby/date's own implementation, which `require "date"` resolves to -- could psych build them?

Measured on master `0d9ab3b1a` (2026-12-09), `spinel 2026.11.29+4527`.

## Reproducer

`ruby t.rb` prints a class and a value for the first four documents under CRuby 3.4 and 4.0; the compiled program raises on the first.

```ruby
require "yaml"
require "date"

[
  ["d: 2025-01-06\n", [Date]],
  ["d: 2025-01-06\n", [Date, Time]],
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
```

| the document | permitted | CRuby | compiled |
|---|---|---|---|
| `d: 2025-01-06` | `[Date]` | `Date`, `2025-01-06` | `NotImplementedError: YAML dates (Date) are not supported in Spinel's psych` |
| `d: 2025-01-06` | `[Date, Time]` | `Date`, `2025-01-06` | the same |
| `t: 2025-01-06T10:00:00+02:00` | `[Time]` | `Time`, `2025-01-06 10:00:00 +0200` | `NotImplementedError` |
| `d: 2025-01-06` | `[]` | `Psych::DisallowedClass` | `Psych::DisallowedClass` -- the same |

Where we meet it: a configuration gem reads its files with `permitted_classes: [Symbol, Date]`, so one date in a project's YAML stops the compiled program with an uncaught error.

`Date._strptime` / `Date.iso8601` from the package give the fields; a `Time` with an offset would need the same `Time.utc` arithmetic the package's own `TIME_RE` already recognises.
