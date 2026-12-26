require "../passwords/confirming"

module Northstar
  # The forms of a year with full tax numbers, for whoever files them. An open session is not enough for this, and every
  # file is written down.
  class VendorTaxFiles::CreateService
    include Passwords::Confirming

    HEAD = ["Year", "Form", "Legal name", "Vendor", "Tax number", "Number of", "Address", "Email", "Amount", "Paid by card", "Sent back", "Reaches the limit"]

    def initialize(@member : Member)
    end

    def call(year : Int32, password : String, code : String?) : String
      login = confirmed(@member, password)
      second = TwoSteps::CheckService.new(login)
      # Counted before the books are opened, because a refusal takes back everything written in them.
      second.count(code)
      file = Books.change(@member.org_id) do |books|
        # Asked again under the lock: they may not be an owner any more.
        still = books.people.any? { |person| person.id == @member.id && person.owner? }
        Northstar.refuse("not_allowed", "Only an owner can take out full tax numbers.") unless still
        forms = forms(books, year)
        Northstar.refuse("wrong_state", "No vendor who gets a form reached the limit in #{year}.") if forms.empty?
        # Waiting for the books takes time too, in which an owner may have shut somebody out with a new password.
        Accounts.while_unchanged(login) do
          second.check(code)
          books.add_tax_file(VendorTaxFile.new(year: year, vendors: forms.size, made_by: @member.id, made_at: books.now))
          written(books, year, forms)
        end
      end
      second.forget
      file
    end

    # Only those a form is due for. The numbers of the others stay where they are.
    private def forms(books : Books, year : Int32) : Array({Vendor, VendorTotal})
      vendors = books.vendors.select(&.gets_form?).to_h { |vendor| {vendor.id, vendor} }
      Books::VendorPaid.totals(books.org_id, year).vendors
        .compact_map { |total| vendors[total.vendor_id]?.try { |vendor| {vendor, total} if total.counted >= Books::VendorPaid.limit(year) } }
        .sort_by! { |vendor, _| vendor.name.downcase }
    end

    private def written(books : Books, year : Int32, forms : Array({Vendor, VendorTotal})) : String
      String.build do |file|
        CsvText.write(file, HEAD)
        forms.each do |vendor, total|
          kind = vendor.tax_number_kind
          CsvText.write(file, [
            year.to_s, vendor.tax_form.try(&.rent?) ? "1099-MISC" : "1099-NEC", vendor.legal_name || "", vendor.name, number(books, vendor),
            kind ? (kind.person? ? "a person" : "a business") : "", (vendor.address || "").gsub('\n', ", "), vendor.email || "",
            CsvText.amount(total.counted), CsvText.amount(total.by_card), CsvText.amount(total.refunded), "yes",
          ])
        end
      end
    end

    private def number(books : Books, vendor : Vendor) : String
      kind = vendor.tax_number_kind
      number = books.tax_number(vendor)
      number && kind ? VendorTaxNumbers.written(number, kind) : ""
    rescue Sealed::Broken
      Northstar.refuse("wrong_state", "The tax number of #{vendor.name} can no longer be opened. Enter it again.")
    end
  end
end
