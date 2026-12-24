module Northstar
  struct PasswordResets::CreateRequest
    include Azu::Request
    getter email : String
    validate email, presence: true, size: 3..254
  end
end
