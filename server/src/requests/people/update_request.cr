module Northstar
  struct People::UpdateRequest
    include Azu::Request
    @[JSON::Field(converter: Northstar::EnumColumn(Northstar::AccessLevel))]
    getter access : AccessLevel
  end
end
