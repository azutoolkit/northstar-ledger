require "./keeping"

module Northstar
  # Connects Mercury with a token somebody made there.
  class Connections::CreateBankService
    include Connections::Keeping

    def call(token : String) : Connections::ShowResponse
      check_now
      keys = Mercury::Keys.new(token.strip)
      keep("mercury", keys, Mercury.new(keys, nil))
    end
  end
end
