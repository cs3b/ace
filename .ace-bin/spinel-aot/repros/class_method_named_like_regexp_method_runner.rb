# The same fault in the shape of ace-support-cli's Runner: the command
# class is chosen from a registry and reaches the parser through an
# instance variable, and the parser is created through a class held in
# an instance variable (`@parser_class.new`).
#
# This is the shape that compiles and runs correctly with the Run 4
# compiler (fec188e8) and is broken by #12931 (merged 2026-11-30):
#
#   fec188e8   {format: :format}
#   300660eb1  C does not compile: assigning to 'sp_RbVal' from
#              incompatible type 'sp_int' (w20.rb:52)
#   c4af4ebb3  undefined method 'options' for class Encode (NoMethodError)
#   e40bbbaf2  undefined method 'options' for class Encode (NoMethodError)
#
# Run: ruby class_method_named_like_regexp_method_runner.rb encode

class Arguable
  def options
    []
  end
end

class Command
  class << self
    def option(name)
      (@options ||= []) << name
    end

    def options
      @options || []
    end
  end
end

class Encode < Command
  option :format

  def call(**)
    0
  end
end

class Version < Command
  def call(**)
    0
  end
end

module CLI
  def self.spinel_command_for(name)
    case name
    when "encode" then Encode
    else Version
    end
  end
end

class Parser
  def initialize(command_class, command_name: nil)
    @command_class = command_class
    @command_name = command_name
  end

  attr_reader :command_class

  def parse(args)
    hash = {}
    command_class.options.each { |option| hash[option] = option }
    hash
  end
end

class Runner
  def initialize(registry, parser_class: Parser)
    @registry = registry
    @parser_class = parser_class
  end

  def call(args)
    command_target, remaining, command_name = resolve_target(args)
    command_class = command_target.is_a?(Class) ? command_target : command_target.class
    parsed = @parser_class.new(command_class, command_name: command_name).parse(remaining)
    command_target.new.call(**parsed)
  end

  private

  def resolve_target(args)
    name = args.first
    command_class = @registry.spinel_command_for(name)
    [command_class, args.drop(1), "prog #{name}"]
  end
end

def find_command_class(name)
  case name
  when "encode" then Encode
  else Version
  end
end

name = ARGV[0]
rest = ARGV.drop(1)
klass = find_command_class(name)
p Parser.new(klass, command_name: "prog #{name}").parse(rest)
