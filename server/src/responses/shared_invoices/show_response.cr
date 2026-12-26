module Northstar
  # What somebody with the link gets. The picture comes along, as a data address: it is shown to nobody without the link.
  # `services` are those it can be paid with right now, and none while a payment is being confirmed.
  value SharedInvoices::ShowResponse, paper : Paper, logo : String?, services : Array(String) = [] of String, confirming : Bool = false do
    def self.of(books : Books, document : Invoice | DepositRequest) : self
      logo = books.logo.try { |bytes| "data:image/jpeg;base64,#{Base64.strict_encode(bytes)}" }
      confirming = document.due > 0 && books.open_checkouts(SentDocument.of(document)).any?(&.status.pending?)
      services = document.due > 0 && !confirming ? books.connections.select(&.live?).map(&.service) : [] of String
      new(paper: Paper.of(books, document), logo: logo, services: services, confirming: confirming)
    end
  end
end
