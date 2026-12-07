# A method receives a Time and an object of a program class that has a
# reader with the same name as a Time method (`day`). The reader's arm
# takes the Time too.
#
# ace-b36ts has exactly this: CompactDate (the Date shim) has
# attr_reader :year, :month, :day and the encoder methods take a Time.
#
# CRuby:  [2025, 1, 5]
#         [2025, 1, 8]
# Spinel (fec188e8, c4af4ebb3, e40bbbaf2): compiles, then
#         undefined method 'day' for an instance of Time (NoMethodError)
# `year` and `month` are answered for both; only `day` is lost.

class CompactDate
  attr_reader :year, :month, :day

  def initialize(year, month, day)
    @year = year
    @month = month
    @day = day
  end
end

def encode(time)
  [time.year, time.month, time.day - 1]
end

p encode(Time.utc(2025, 1, 6, 12, 30, 0))
p encode(CompactDate.new(2025, 1, 9))
