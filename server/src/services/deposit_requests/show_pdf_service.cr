require "./finding"

module Northstar
  # What the PDF of a deposit request shows.
  class DepositRequests::ShowPdfService
    include Delivering
    include DepositRequests::Finding

    def initialize(@books : Books)
    end

    def call(id : String) : {Paper, Bytes?}
      on_paper(request(id))
    end
  end
end
