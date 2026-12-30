A class method whose name Regexp also owns (`options`, `source`, `names`, …) is called on a Class value, and an unrelated class or module of the program defines an **instance** method or reader of the same name. Spinel compiles the call to the Regexp's arm alone, and the program raises a `NoMethodError` CRuby does not:

```
undefined method 'options' for class Encode (NoMethodError)
```

Measured on master `0d9ab3b1a` (2026-12-09), `spinel 2026.11.29+4527`, macOS arm64, Apple clang 21.0. No diagnostic is printed.

## Reproducer

`ruby t.rb encode` prints `[:format]` with CRuby 3.4 and 4.0; the compiled program raises.

```ruby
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
```

Take the `Arguable` class out and the program is correct. `require "optparse"` brings exactly such a method — `OptionParser::Arguable#options` — so any program that uses optparse and has a class method named `options` is hit; that is where we met it.

## Versions

| compiler | the program above | the Runner shape (below) |
|---|---|---|
| `fec188e8` (2026-09-12) | the generated C does not compile: `passing 'sp_int' to parameter of incompatible type 'sp_RbVal'` | correct |
| `300660eb1` (merge of #12931) | the generated C does not compile | the generated C does not compile: `assigning to 'sp_RbVal' from incompatible type 'sp_int'` |
| `c4af4ebb3`, `e40bbbaf2`, `0d9ab3b1a` | `NoMethodError` at run time | `NoMethodError` at run time |

So #12931 turned an older mis-typing (a C error) into a program that compiles and raises. The Runner shape is the one that was correct before it: a class picked from a registry reaches a parser through an instance variable, and the parser is created through a class held in an instance variable.

```ruby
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
end

class Version < Command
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
```

`ruby runner.rb encode` prints `{format: :format}` with CRuby.

## What is emitted

For `p command_class.options` in the short program (`-c`):

```c
sp_puts_line(sp_poly_inspect((_t4 ? sp_box_int(sp_re_options((void *)(_t4)))
  : (sp_raise_nomethod(sp_nomethod_msg("options", _gcf.v[0])), sp_box_int(sp_re_options((void *)(_t4)))))));
```

The Regexp arm and a raise, nothing for a Class value — and the call is typed as the Regexp's Integer, while `Encode.options` answers an Array. With the `Arguable` class taken out, the same call is `(_gcf.v[0].tag == SP_TAG_CLASS) ? <Encode's method, boxed> : <the Regexp arm>` and the program prints `[:format]`.

## Two decisions that disagree

Read with a few `fprintf`s under an environment variable; the function names are from `0d9ab3b1a`.

- `cplan_cls_value_arm` (`src/call_plan.c`) stands the class-method dispatch down: `cplan_boxed_own_arm(c, "options", 0)` is true because `Arguable#options` gives the name an instance arm. The comment there expects the general dispatch to arm the class methods together with the instance methods.
- The Regexp surface in `emit_poly_call` (`src/codegen_call_recv.c`) answers the call before that dispatch is reached. `want_rx` is 1, `native_owns` is 0, and `poly_recv_cls_method_owns` is 0 because `poly_recv_class_values` leaves the receiver's class values unbounded (`target` may be a Class or an instance), so the Regexp-only arm is emitted.
- `infer_poly_call`'s `AN_POLY_RE_RULES` (`src/analyze_infer_recv.c`) types the call as the Regexp's under the same condition. That is the older C error: the slot is a boxed value, the call says `sp_int`.

## A change that fixes it for us

We carry this locally; it makes the Regexp surface stand down where the general dispatch serves the call and the receiver may hold a Class value answering the name. It applies to `c4af4ebb3`, `e40bbbaf2` and `0d9ab3b1a`; the offsets below are `0d9ab3b1a`'s.

```diff
diff --git a/src/analyze_infer_recv.c b/src/analyze_infer_recv.c
--- a/src/analyze_infer_recv.c
+++ b/src/analyze_infer_recv.c
@@ -2071,7 +2071,11 @@ int infer_poly_call(Compiler *c, int id, TyKind rt, TyKind *out) {
     };
     const AnPolyRule *rr = an_poly_rule_find(c, AN_POLY_RE_RULES, name, argc, argv, has_blk);
     if (rr) {
-      if (poly_recv_cls_method_owns(c, id, name)) {
+      /* (the emission's twin: a Class value the receiver may hold answers by
+         its class method of the name, which the general dispatch arms also
+         where a class of the program gives the name an instance arm) */
+      if (poly_recv_cls_method_owns(c, id, name) ||
+          (cplan_boxed_own_arm(c, name, argc) && cplan_boxed_cmethod(c, id, name))) {
         if (cls_fact_may_hold_builtin(c, recv, CORE_REGEXP)) { *out = TY_POLY; return 1; }
       } else {
         *out = rr->ret; return 1;
diff --git a/src/codegen_call_recv.c b/src/codegen_call_recv.c
--- a/src/codegen_call_recv.c
+++ b/src/codegen_call_recv.c
@@ -20644,6 +20644,14 @@ int emit_poly_call(Compiler *c, int id, Buf *b) {
     int native_owns = 0;
     for (int k = 0; want_rx && k < c->nclasses && !native_owns; k++)
       native_owns = c->classes[k].is_native_class && comp_poly_arm_defines(c, k, name);
+    /* (a Class value the receiver may hold answers by its class method of the
+       name. Where a class of the program gives the name an instance arm too
+       (cplan_boxed_own_arm) that dispatch serves the call and arms the class
+       methods with the instance methods -- also for a receiver the walk
+       leaves unbounded (cplan_boxed_cmethod) -- so the Regexp's arm must
+       stand down: it raised NoMethodError for the class) */
+    if (want_rx && !native_owns && !poly_recv_cls_method_owns(c, id, name) &&
+        cplan_boxed_own_arm(c, name, argc) && cplan_boxed_cmethod(c, id, name)) want_rx = 0;
     if (want_rx && (native_owns || poly_recv_cls_method_owns(c, id, name))) {
       want_rx = 0;
       if (nt_kind(nt, recv) == NK_LocalVariableReadNode && repr_of(c, id).kind == RK_BOXED) {
```

With it both programs above print CRuby's answer, and so does the program we found it in (a CLI with 70 differential cases against CRuby). Without a change in any outcome: `test/poly_regexp_user_reader_same_name.rb` (the test of #12931), and every test of the suite whose name matches `regexp`, `boxed` or `poly_re` — 386 on `e40bbbaf2`, 395 on `0d9ab3b1a` — each run with and without the change. On `e40bbbaf2` also the 714 `poly_*` tests: the same 710 print their expected output and the same four `poly_io_*` fail, with and without the change. I have not run `make gate`. I do not know whether this is the right place for the decision — only that it is where the two answers disagree.
