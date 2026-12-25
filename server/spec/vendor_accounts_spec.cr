require "./spec_helper"
require "./support/office"

module Northstar::Specs
  # A company with a vendor and two people who may approve.
  private class Payer
    getter office = Office.new
    getter owner = Visitor.new
    getter other = Visitor.new
    getter vendor = "v-fern"

    def initialize(last4 = "")
      Books.change(@office.org_id, &.add_vendor(Vendor.new(id: @vendor, name: "Fern & Field", bank_last4: last4)))
      @owner.sign_in(@office.email)
    end

    def with_colleague(access = AccessLevel::BOOKKEEPER) : self
      @other.sign_in(@office.add("Bo", access)[1])
      self
    end

    def enter(by = @owner, number = "9988770042", routing = "021000021", vendor = @vendor)
      by.send("/v1/vendors/#{vendor}/account", {holder: " Fern  & Field LLC ", routing: routing, number: number, kind: "CHECKING", business: true})
    end

    def confirm(account, by = @other, number = "9988770042", vendor = @vendor, routing = "021000021")
      by.send("/v1/vendors/#{vendor}/account/confirm", {accountId: account, routing: routing, number: number})
    end

    # What stands, as the vendor's digits and how far they are.
    def standing : Array({String, String})
      Books.view(@office.org_id, &.vendor_accounts).map { |account| {account.last4, account.status.to_s} }
    end
  end

  private def self.id_of(answer) : String
    answer[1]["account"]["id"].as_s
  end

  private def self.code_of(answer) : {Int32, String}
    {answer[0], answer[1]["error"]["code"].as_s}
  end

  describe "Where a vendor is paid" do
    it "is entered by one person and confirmed by another" do
      payer = Payer.new.with_colleague
      entered = payer.enter
      entered[0].should eq 200
      entered[1]["account"]["holder"].should eq "Fern & Field LLC"
      payer.standing.should eq [{"0042", "WAITING"}]
      code_of(payer.confirm(id_of(entered), by: payer.owner)).should eq({422, "same_approver"})
      payer.confirm(id_of(entered), number: "99 8877-0042")[0].should eq 200
      payer.standing.should eq [{"0042", "CONFIRMED"}]
      Books.view(payer.office.org_id) { |books| books.numbers_of(books.vendor_accounts.first).number }.should eq "9988770042"
    end

    it "is confirmed by the only person there is" do
      payer = Payer.new.with_colleague(AccessLevel::VIEWER)
      payer.confirm(id_of(payer.enter), by: payer.owner)[0].should eq 200
    end

    it "shows and keeps no number in the open" do
      payer = Payer.new.with_colleague
      entered = payer.enter
      confirmed = payer.confirm(id_of(entered))
      [entered, confirmed].each do |answer|
        answer[1].to_json.should_not contain "9988770042"
        answer[1].to_json.should_not contain "021000021"
      end
      shown = payer.owner.get("/v1/books")[1]
      shown["vendorAccounts"].as_a.map { |account| {account["last4"], account["status"]} }.should eq [{"0042", "CONFIRMED"}]
      shown.to_json.should_not match(/9988770042|021000021/)
      kept = DATABASE.with_connection(&.query_one("SELECT row_to_json(a)::text FROM vendor_accounts a WHERE org_id = $1", payer.office.org_id, as: String))
      kept.should_not contain "9988770042"
      kept.should_not contain "021000021"
      DATABASE.with_connection(&.query_one("SELECT count(*) FROM commands WHERE org_id = $1", payer.office.org_id, as: Int64)).should eq 0
    end

    it "is not confirmed by whoever guesses the number" do
      payer = Payer.new.with_colleague
      account = id_of(payer.enter)
      # The right account at another bank is somebody else's.
      code_of(payer.confirm(account, routing: "011401533")).should eq({422, "wrong_number"})
      4.times { code_of(payer.confirm(account, number: "1111110042")).should eq({422, "wrong_number"}) }
      payer.confirm(account)[0].should eq 429
      payer.standing.should eq [{"0042", "WAITING"}]
    end

    it "stays the one before until the new one is confirmed" do
      payer = Payer.new.with_colleague
      payer.confirm(id_of(payer.enter))
      passed_over = id_of(payer.enter(number: "5550001"))
      second = id_of(payer.enter(number: "5550002"))
      payer.standing.should eq [{"0042", "CONFIRMED"}, {"0002", "WAITING"}]
      code_of(payer.confirm(passed_over, number: "5550001")).should eq({409, "stale"})
      payer.confirm(second, number: "5550002")[0].should eq 200
      payer.standing.should eq [{"0002", "CONFIRMED"}]
      left = DATABASE.with_connection(&.query_one("SELECT count(sealed_numbers) FROM vendor_accounts WHERE org_id = $1", payer.office.org_id, as: Int64))
      left.should eq 1
    end

    it "is the account on the approved bills" do
      payer = Payer.new("4402").with_colleague
      code_of(payer.enter).should eq({422, "bank_unverified"})
      account = id_of(payer.enter(number: "12344402"))
      sql "UPDATE vendors SET bank_last4 = '7731' WHERE org_id = $1", payer.office.org_id
      code_of(payer.confirm(account, number: "12344402")).should eq({422, "bank_unverified"})
    end

    it "takes only numbers that can be right" do
      payer = Payer.new
      code_of(payer.enter(routing: "021000012")).should eq({422, "invalid_input"})
      code_of(payer.enter(number: "12a45")).should eq({422, "invalid_input"})
      code_of(payer.enter(vendor: "v-nobody")).should eq({404, "not_found"})
      payer.standing.should be_empty
    end

    it "is removed by one person" do
      payer = Payer.new.with_colleague
      account = id_of(payer.enter)
      payer.confirm(account)
      payer.owner.send("/v1/vendors/#{payer.vendor}/account/#{account}", method: "DELETE")[0].should eq 200
      payer.standing.should be_empty
      payer.owner.send("/v1/vendors/#{payer.vendor}/account/#{account}", method: "DELETE")[0].should eq 404
    end

    it "is nothing for viewers, strangers or another company" do
      payer = Payer.new.with_colleague(AccessLevel::VIEWER)
      payer.enter(by: payer.other)[0].should eq 403
      payer.enter(by: Visitor.new)[0].should eq 401
      account = id_of(payer.enter)
      code_of(payer.confirm(account, by: Payer.new.owner)).should eq({409, "stale"})
    end

    it "does not change once it is entered, whoever asks PostgreSQL" do
      payer = Payer.new.with_colleague
      payer.confirm(id_of(payer.enter))
      ["holder = 'Somebody else'", "sealed_numbers = 'x'", "status = 'WAITING', confirmed_by = NULL, confirmed_at = NULL"].each do |change|
        refused_by("vendor_account_is_fixed") { sql "UPDATE vendor_accounts SET #{change} WHERE org_id = $1", payer.office.org_id }
      end
    end
  end
end
