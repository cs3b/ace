# A method receives a Time and an object of a program class that has an
# `attr_reader` with the same name as a Time method (`day`). The call is
# compiled to the reader's switch alone, and the Time raises.
#
# ace-b36ts has exactly this: CompactDate (the Date shim) had
# attr_reader :year, :month, :day and the encoder methods take a Time.
#
# CRuby:  5
#         8
# Spinel (fec188e8, c4af4ebb3, e40bbbaf2): compiles, then
#         undefined method 'day' for an instance of Time (NoMethodError)
#
# Written as `def day; @day; end` the class works with every compiler:
# only the attr_reader form loses the Time. `year` and `month` keep
# their Time arm as readers too; only `day` does. The Date shim writes
# its three readers out for that reason.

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
