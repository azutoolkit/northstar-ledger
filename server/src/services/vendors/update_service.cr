require "./terms"

module Northstar
  # Changes how a vendor is reached and how long their bills may take. The name stays: bills are recognized by it.
  class Vendors::UpdateService
    include CommandService
    include Vendors::Terms

    def call(id : String, terms_days : Int32?, email : String?, phone : String?, address : String?) : Vendors::ChangeResponse
      known = @books.vendor(id) || Northstar.refuse("not_found", "This vendor is not in these books.")
      vendor = described(known, terms_days, email, phone, address)
      @books.save_vendor(vendor)
      Vendors::ChangeResponse.new(vendor: vendor)
    end
  end
end
