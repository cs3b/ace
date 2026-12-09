`Psych::SyntaxError` carries a different position, or a different problem, than libyaml's for five malformed documents of ten I tried. Measured on master `0d9ab3b1a` (2026-12-09), `spinel 2026.11.29+4527`, against Psych 5.3.1 (libyaml) of CRuby 3.4.8. A program that prints the error it was given -- ours says `Failed to parse YAML: #{e.message}` -- prints another text compiled than under CRuby.

## Reproducer

`ruby t.rb` under CRuby and the compiled program; the lines that differ:

```ruby
require "yaml"

[
  "- a\n- b: 1\n  c\n",
  "a: 1\nb\n",
  "a: x\n*undefined\n",
  "a: 1\n\tb: 2\n",
  "%YAML 1.2\n%TAG ! tag:example.com,2000:\n---\nf\nx: *!\n"
].each do |text|
  begin
    Psych.safe_load(text, aliases: true)
    puts "ok"
  rescue Psych::SyntaxError => e
    puts "#{e.message} (line #{e.line} column #{e.column})"
  end
end
```

| the document | CRuby (libyaml) | compiled (the psych package) |
|---|---|---|
| `- a` / `- b: 1` / `  c` | could not find expected ':' while scanning a simple key at line 3 **column 3** | the same text at line 3 **column 4** |
| `a: 1` / `b` | could not find expected ':' while scanning a simple key at line 2 **column 1** | the same text at line 2 **column 2** |
| `a: x` / `*undefined` | could not find expected ':' while scanning a simple key at line 2 **column 1** | the same text at line 2 **column 11** |
| `a: 1` / tab + `b: 2` | found a tab character that violates indentation while scanning a plain scalar at line 1 column 4 | mapping values are not allowed in this context at line 2 column 3 |
| `%YAML 1.2` / `%TAG ! …` / `---` / `f` / `x: *!` | mapping values are not allowed in this context at line 5 column 2 | did not find expected <document start> at line 5 column 1 |

Five other documents give the same message and position in both: bad indentation in a block mapping (`did not find expected key`), an unterminated single- and double-quoted scalar (`found unexpected end of stream`), an unterminated flow mapping and sequence. The package's own `test/psych_errors.rb` covers other shapes; the simple-key one has no row.

## Where I think the first three come from

The package's scanner (`packages/psych/psych.rb`, `parse_block_mapping`):

```ruby
error("could not find expected ':'", "while scanning a simple key") unless byte == 58
```

`error(problem, context, line = @line, column = col)` takes the scanner's current position -- after the key and the spaces that follow it. libyaml reports the mark of the simple key, where it began (`yaml_parser_fetch_value` passes `simple_keys.top[-1].mark`). With the mark saved where the key starts, the three rows above should read as libyaml's.

I have not looked for the cause of the last two rows. I have not run `make gate`.
