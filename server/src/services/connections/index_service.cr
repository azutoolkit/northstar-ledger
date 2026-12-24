module Northstar
  # Every service there is, connected or not.
  class Connections::IndexService
    def initialize(@books : Books)
    end

    def call : Array(Connections::ShowResponse)
      PaymentService::NAMES.keys.map { |service| Connections::ShowResponse.of(@books, service) }
    end
  end
end
