A registry module kept in an instance variable is asked `const_defined?` -- after `respond_to?` answered true -- and the call is compiled wrong: on current master it raises a `NoMethodError` CRuby does not, on the compiler of September it answered `false` where CRuby answers `true`. The program needs, beside that call, a Class-or-instance value handed to `.new`. Two ways to get there, each with its own reproducer:

| | since | reproducer |
|---|---|---|
| 1 | `e038de3e6` (2026-12-06, "Bind a block parameter nothing typed as a boxed argument of a typed callee", fixes #13898) | `t1.rb` below |
| 2 | at least `fec188e8` (2026-09-12) | `t2.rb` below |

Measured on master `0d9ab3b1a` (2026-12-09), `spinel 2026.11.29+4527`, macOS arm64, Apple clang 21.0, and with `fec188e8`. No diagnostic is printed. Where we meet it: `Ace::Support::Cli::Runner` asks its registry for `PROGRAM_NAME` this way, and the program requires `"json"`.

## 1. The regression of `e038de3e6`

`ruby t1.rb` prints two lines with CRuby 3.4 and 4.0; the compiled program raises on the first. Correct with `fec188e8`; `git bisect` between `fec188e8` and `c4af4ebb3` names `e038de3e6` as the first bad commit, and reverting its 14 lines in `src/analyze_pass.c` on `0d9ab3b1a` makes the program correct again. The test that commit added (`test/block_param_over_boxed_receiver_binds_typed_callee.rb`) still prints its expected output with the revert.

```ruby
class Command
  def self.description
    "a command"
  end

  def self.options
    []
  end
end

class Parser
  def initialize(command_class, command_name: nil)
    @command_class = command_class
  end

  def parse(args)
    args
  end
end

module Program
  PROGRAM_NAME = "prog"

  def self.resolve(args)
    name = args.first
    [name == "other" ? Command.new : Command, args.drop(1)]
  end
end

class Runner
  def initialize(registry, parser_class: Parser)
    @registry = registry
    @parser_class = parser_class
  end

  def call(args:)
    command_target, remaining = @registry.resolve(args)
    command_class = command_target.is_a?(Class) ? command_target : command_target.class
    parsed = @parser_class.new(command_class, command_name: "prog").parse(remaining)
    [command_class, parsed, resolve_program_name]
  end

  private

  def resolve_program_name
    if @registry.respond_to?(:const_defined?) && @registry.const_defined?(:PROGRAM_NAME)
      @registry.const_get(:PROGRAM_NAME)
    else
      File.basename($PROGRAM_NAME)
    end
  end
end

runner = Runner.new(Program)
p runner.call(args: ["encode", "x"])
p runner.call(args: ["other"])
```

Each row is the program with one change, compiled and run on master:

| the change | result |
|---|---|
| as above | `NoMethodError` for the module |
| the parser's `initialize` stores nothing, or has no instance variable at all | the same |
| the parser stores `command_class.name` (a String) | the same |
| the registry resolves to a class only, or to an instance only; or no registry: a ternary answers the target | the same |
| no `respond_to?` guard; `resolve_program_name` asked before the parser is built; the registry is a class | the same |
| `parser_class = Parser` in a local, then `parser_class.new(command_class, ...)` | correct — unless the program has part 2's construct too |
| `command_class` replaced by the constant `Command` | correct |
| `@registry.respond_to?(:name) && @registry.name` instead of `const_defined?` | correct |

## 2. The older one: a `.new` on a class held in an instance variable, anywhere

`ruby t2.rb` prints `[1]` and `[Command, ["x"], "prog"]` with CRuby; the compiled program raises on the second line (master) or prints the executable's own name in place of `prog` (`fec188e8`: `const_defined?` answered false, so the name fell back to `File.basename($PROGRAM_NAME)`). `Loader` is one way to write the construct. The bundled json package has a weaker variant of it (`ac.new`, `dc.new(v)`, `oc.new` in `packages/json/json.rb`): with `require "json"` in the program, part 1's Runner is mis-compiled on current master too -- also with `e038de3e6` reverted -- but is still correct with `fec188e8`. So a change between those two compilers widened part 2; I have not bisected that one. Either way, a program that uses the Runner shape and requires `"json"` is hit on current master.

```ruby
class Item
  attr_reader :value

  def initialize(value)
    @value = value
  end
end

class Loader
  def initialize(item_class)
    @item_class = item_class
  end

  def load(values)
    values.map { |value| @item_class.new(value) }
  end
end

class Command
  def self.description
    "a command"
  end
end

class Parser
  def initialize(command_class, command_name: nil)
    @command_class = command_class
  end

  def parse(args)
    args
  end
end

module Program
  PROGRAM_NAME = "prog"

  def self.resolve(args)
    [Command, args.drop(1)]
  end
end

class Runner
  def initialize(registry, parser_class: Parser)
    @registry = registry
    @parser_class = parser_class
  end

  def call(args:)
    command_target, remaining = @registry.resolve(args)
    command_class = command_target.is_a?(Class) ? command_target : command_target.class
    parsed = @parser_class.new(command_class, command_name: "prog").parse(remaining)
    [command_class, parsed, resolve_program_name]
  end

  private

  def resolve_program_name
    if @registry.respond_to?(:const_defined?) && @registry.const_defined?(:PROGRAM_NAME)
      @registry.const_get(:PROGRAM_NAME)
    else
      File.basename($PROGRAM_NAME)
    end
  end
end

loader = Loader.new(Item)
p loader.load([1]).map(&:value)
p Runner.new(Program).call(args: ["encode", "x"])
```

Each row is the program with one change, compiled and run on master with `e038de3e6` reverted (to see part 2 alone); on `fec188e8` the same rows give the same answers, the executable's name for `prog` where this table says fault:

| the change | result |
|---|---|
| as above | fault |
| `Loader` builds through the constant: `Item.new(value)` | correct |
| no `Loader` at all | correct |
| `Loader#load` builds one item, no block: `@item_class.new(values.first)` | fault |
| the Runner without a parser: `[@registry.resolve(args), resolve_program_name]` | correct |
| the parser given a constant: `command_class = Command` | correct |
| the parser through a local: `parser_class = Parser; parser_class.new(command_class, ...)` | fault |

So part 2 takes three things: a `.new` on a class held in an instance variable, somewhere; a `.new` -- on anything -- given a value that may be a Class or an instance; and a Module method that reflects on a class value (`const_defined?`), called on a class held in an instance variable. Part 1 drops the first.

## What is emitted

For `@registry.const_defined?(:PROGRAM_NAME)` the generated code is a chain of about thirty arms, one per class the analysis takes the receiver to hold:

```c
(({ sp_RbVal _t1 = self->iv_registry; sp_poly_equal(_t1, sp_box_class(((sp_Class){-123}))) })
   ? ((void)(((sp_Class){-123})), 0) : ({ /* the next class object */ ... })
   : ((sp_raise_cls("NoMethodError", sp_nomethod_msg_args("const_defined?", receiver, 1, ...)), 0), 0))
```

The module -- the only value `@registry` is ever given, `Runner.new(Program)` at the top level -- is not among them, so the run takes the last arm (with the September compiler, an arm that answers 0). `respond_to?` beside it is compiled as a range check over class ids and answers true.

From the call planner's comment on `cpoly_cls_value_trials` (`src/call_plan.c`) these arms are the "class-value trial arms ... a Class value the receiver can hold (as far as the walk bounds them)", so the walk that bounds the class values of `@registry` is where I would look. I have not run `make gate`.
