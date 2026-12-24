require "./delivering"

module Northstar
  # What the PDF of a finalized invoice shows.
  class Invoices::ShowPdfService
    include Invoices::Delivering

    def initialize(@books : Books)
    end

    def call(invoice_id : String) : {Paper, Bytes?}
      {Paper.of(@books, finalized(invoice_id)), @books.logo}
    end
  end
end
