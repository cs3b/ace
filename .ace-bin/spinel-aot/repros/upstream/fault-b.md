A method takes a `Time` and an object of a program class, and that class has a **reader** named like a `Time` method — `attr_reader :day`, a `Struct` member or a `Data` member. The call is compiled to the reader's arm alone, and the program raises a `NoMethodError` CRuby does not:

```
undefined method 'day' for an instance of Time (NoMethodError)
```

Measured on master `0d9ab3b1a` (2026-12-09), `spinel 2026.11.29+4527`, macOS arm64, Apple clang 21.0, and with `fec188e8` (2026-09-12). No diagnostic is printed.

## Reproducer

```ruby
class CompactDate
  attr_reader :day

  def initialize(day)
    @day = day
  end
end

def encode(time)
  time.day - 1
end

p encode(Time.utc(2025, 1, 6, 12, 30, 0))
p encode(CompactDate.new(9))
```

CRuby 3.4 and 4.0 print `5` and `8`; the compiled program raises on the first line.

## What differs

| the program | result |
|---|---|
| as above | `NoMethodError` for the Time |
| `CompactDate = Struct.new(:day)` | the same |
| `CompactDate = Data.define(:day)` | the same |
| `def day; @day; end` instead of `attr_reader :day` | correct: `5`, `8` |
| `attr_reader :year, :month`, and the method reads `time.year` and `time.month` | correct for both |
| the method called with the `CompactDate` alone, or with the `Time` alone | correct |

So the trigger is a reader named `day` beside a receiver that may be a `Time` or the reader's class.

## What is emitted

With `attr_reader :day` the call is an inline switch over the object's class id; its default arm only raises:

```c
{ sp_RbVal _t1 = lv_time; sp_oint _t2 = sp_oint_nil();
  switch ((_t1.tag == SP_TAG_OBJ ? _t1.cls_id : 0x7fffffff)) {
    case 0: _t2 = sp_oint_of(((sp_CompactDate *)_t1.v.p)->iv_day); break;
    default: sp_raise_nomethod(sp_nomethod_msg("day", _t1)); break; }
  _t2; }
```

With `def day` written out the call goes through the dispatch function, whose default arm answers a Time:

```c
static sp_int sp_pd_97737a56(sp_RbVal _t0) { sp_int _t1 = 0;
  switch ((_t0.tag == SP_TAG_OBJ ? _t0.cls_id : 0x7fffffff)) {
    case 0: _t1 = sp_CompactDate_day(((sp_CompactDate *)_t0.v.p)); break;
    default: _t1 = ({ sp_RbVal _t2 = _t0; _t2.tag == SP_TAG_OBJ && _t2.cls_id == SP_BUILTIN_TIME
      ? sp_time_mday((sp_Time *)_t2.v.p)
      : (sp_int)(sp_raise_nomethod(sp_nomethod_msg("day", _t2)), 0); }); break; }
  …
```

The reader form also types the call as a nilable Integer (`sp_oint`) where the method form has `sp_int`.

I have not reduced it to a place in the compiler. The comment on the Time-accessor rule in `infer_poly_call` (`src/analyze_infer_recv.c`) names this collision — "declined when any class exposes a reader of the name (e.g. Struct member `day`, #3239)" — so the rule probably stands down correctly and the reader switch that follows is what loses the Time arm; `year` and `month` keep theirs in the same program.
