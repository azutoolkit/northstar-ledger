require "./changing"
require "./drafting"

module Northstar
  # Saves a draft, or starts one.
  class Invoices::SaveService
    include CommandService
    include Invoices::Changing
    include Invoices::Drafting

    def call(id : String, revision : Int32, terms : InvoiceTerms) : Invoices::ChangeResponse
      answer("save_invoice", store(draft(id, revision, terms)))
    end
  end
end
