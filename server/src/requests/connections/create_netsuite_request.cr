module Northstar
  struct Connections::CreateNetSuiteRequest
    include Azu::Request
    getter address : String
    @[JSON::Field(key: "clientId")]
    getter client_id : String
    @[JSON::Field(key: "certificateId")]
    getter certificate_id : String
    validate address, presence: true, size: 1..200
    validate client_id, presence: true, size: 1..200, match: /\A\s*[\x21-\x7e]+\s*\z/
    validate certificate_id, presence: true, size: 1..200, match: /\A\s*[\x21-\x7e]+\s*\z/
  end
end
