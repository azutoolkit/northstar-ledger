module Northstar
  struct Period
    include JSON::Serializable
    include DB::Serializable
    include DB::Serializable::NonStrict

    @[JSON::Field(converter: Northstar::Dates::WIRE)]
    @[DB::Field(key: "start_date")]
    getter start : Day
    @[JSON::Field(converter: Northstar::Dates::WIRE)]
    @[DB::Field(key: "end_date")]
    getter end : Day
    @[JSON::Field(converter: Northstar::EnumColumn(Northstar::PeriodStatus))]
    @[DB::Field(converter: Northstar::EnumColumn(Northstar::PeriodStatus))]
    getter status : PeriodStatus

    def initialize(*, @start, @end, @status)
    end

    # "December 2026"
    def name : String
      start.to_s("%B %Y")
    end

    # Whether entries may be posted on this day.
    def takes?(day : Day) : Bool
      status.open? && start <= day <= self.end
    end
  end
end
