module Northstar
  struct People::CreateRequest
    include Azu::Request
    getter name : String
    getter email : String
    @[JSON::Field(converter: Northstar::EnumColumn(Northstar::AccessLevel))]
    getter access : AccessLevel
    validate name, presence: true, size: 1..200
    validate email, presence: true, size: 3..254
  end
end
