module Northstar
  struct Connections::CreateBankRequest
    include Azu::Request
    getter token : String
    validate token, presence: true, size: 1..500, match: /\A\s*[\x21-\x7e]+\s*\z/
  end
end
