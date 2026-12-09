require "yaml"

# Error marks: libyaml reports where the construct it was scanning began
# (the simple key, the quoted scalar), the package the position it stopped at.
[
  "- a\n- b: 1\n  c\n",       # a block sequence item that starts a mapping, then a key without ':'
  "a: 1\nb\n",                # a key without ':' at the top level
  "a:\n  b: 1\n c: 2\n",      # bad indentation
  "a: 'x\nb: 1\n",            # unterminated single-quoted scalar
  "a: \"x\nb: 1\n",           # unterminated double-quoted scalar
  "{a: 1\n",                  # unterminated flow mapping
  "a: [1, 2\nb: 3",           # unterminated flow sequence
  "a: x\n*undefined\n",       # an alias to an anchor that was never set
  "a: 1\n\tb: 2\n",           # a tab in the indentation
  "%YAML 1.2\n%TAG ! tag:example.com,2000:\n---\nf\nx: *!\n" # an anchor after a tag handle
].each do |text|
  begin
    YAML.safe_load(text, aliases: true)
    puts "ok"
  rescue Psych::SyntaxError => e
    puts "#{e.class}: #{e.message} (line #{e.line} column #{e.column})"
  rescue StandardError => e
    puts "#{e.class}: #{e.message}"
  end
end
