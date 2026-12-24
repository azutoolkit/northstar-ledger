module Northstar
  struct Passwords::UpdateRequest
    include Azu::Request
    getter password : String
    @[JSON::Field(key: "newPassword")]
    getter new_password : String
    validate password, presence: true, size: 1..200
    validate new_password, presence: true, size: 1..200
  end
end
