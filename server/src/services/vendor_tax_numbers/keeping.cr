module Northstar
  # What entering and removing a tax number share. Neither is a command: a command keeps what it was sent.
  module VendorTaxNumbers::Keeping
    def initialize(@member : Member)
    end

    private def change(vendor_id : String, & : Books, Vendor -> Vendor) : VendorTaxNumbers::ChangeResponse
      Books.change(@member.org_id) do |books|
        # Asked again under the lock: they may have been removed, or made a viewer, meanwhile.
        still = books.people.any? { |person| person.id == @member.id && person.approver? }
        Northstar.refuse("not_allowed", "You can no longer change these books.") unless still
        vendor = books.vendor(vendor_id) || Northstar.refuse("not_found", "This vendor is not in these books.")
        changed = yield books, vendor
        books.save_vendor(changed)
        VendorTaxNumbers::ChangeResponse.new(vendor: changed)
      end
    end
  end
end
