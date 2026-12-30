# Run: ruby variable_class_new.rb
#
# Somewhere in a program a `.new` is called on a class held in an instance
# variable, and somewhere else a registry module is asked `const_defined?`
# -- after `respond_to?` answered true -- and the call is compiled wrong:
# on current master it raises
#
#   undefined method 'const_defined?' for module Program (NoMethodError)
#
# and the compiler of September answered false (the name fell back to
# the executable's). The Runner shape (a registry that hands a
# Class-or-instance value to a parser) is the other ingredient. This is
# the older of fault C's two triggers (present with fec188e8); the table
# of what differs is in upstream/fault-c.md.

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
