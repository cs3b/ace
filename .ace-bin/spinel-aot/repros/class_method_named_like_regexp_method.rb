# A class method whose name Regexp also owns (`options`, `source`, `names`,
# ...) is called on a Class value, while an unrelated class of the program
# defines an INSTANCE method of the same name and is never instantiated.
#
# optparse brings exactly that instance method: OptionParser::Arguable#options.
#
# CRuby:  [:format]
# Spinel (c4af4ebb3 .. e40bbbaf2, 2026-12-07/08): compiles without a
#   diagnostic, then at run time
#     undefined method 'options' for class Encode (NoMethodError)
# Spinel (fec188e8, 2026-09-12, and the merge commit of #12931): the
#   generated C does not compile
#     returning 'sp_int' from a function with incompatible result type 'sp_RbVal'
#
# Run: ruby class_method_named_like_regexp_method.rb encode

class Arguable
  def options
    []
  end
end

class Encode
  class << self
    def options
      [:format]
    end
  end
end

target = ARGV[0] == "encode" ? Encode : Encode.new
command_class = target.is_a?(Class) ? target : target.class

p command_class.options
