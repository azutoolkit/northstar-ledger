module Northstar
  # What a refusal looks like to whoever asked: `{"error": {"code", "message"}}`, with a status that fits the code.
  module RefusalResponse
    STATUS = {
      "not_found"       => HTTP::Status::NOT_FOUND,
      "stale"           => HTTP::Status::CONFLICT,
      "already_decided" => HTTP::Status::CONFLICT,
      "already_posted"  => HTTP::Status::CONFLICT,
      "key_reused"      => HTTP::Status::CONFLICT,
      "books_disagree"  => HTTP::Status::CONFLICT,
      "not_allowed"     => HTTP::Status::FORBIDDEN,
      "not_right"       => HTTP::Status::UNAUTHORIZED,
      "code_required"   => HTTP::Status::UNAUTHORIZED,
      "wrong_code"      => HTTP::Status::UNAUTHORIZED,
      "link_gone"       => HTTP::Status::GONE,
    }

    def self.of(refusal : Refusal) : Azu::Response::Error
      of(STATUS.fetch(refusal.code, HTTP::Status::UNPROCESSABLE_ENTITY), refusal.code, refusal.message.to_s)
    end

    def self.of(status : HTTP::Status, code : String, message : String) : Azu::Response::Error
      Azu::Response::Error.new(message, status, code: code)
    end
  end
end
