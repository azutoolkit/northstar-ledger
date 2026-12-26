require "./finalized"

module Northstar
  # What the PDF of a finalized invoice shows.
  class Invoices::ShowPdfService
    include Delivering
    include Invoices::Finalized

    def initialize(@books : Books)
    end

    def call(id : String) : {Paper, Bytes?}
      on_paper(finalized(id))
    end
  end
end
