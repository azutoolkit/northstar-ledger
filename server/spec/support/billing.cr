require "./office"

module Northstar::Specs
  # An office with one finalized invoice over $30.00, whose customer has its link.
  class Billing
    getter office = Office.new
    getter visitor = Visitor.new
    getter stranger = Visitor.new

    def initialize
      @visitor.sign_in(@office.email)
      @visitor.command("/v1/letterhead", {address: "1 Quay\nPort", instructions: "To account 12"}, "PUT")
      @visitor.command("/v1/customers", {id: "c1", name: "Harbor Inn", termsDays: 30, email: "pay@harbor.example"})
      add_invoice("i1")
    end

    def add_invoice(id : String, price : Int32 = 1500, tax_bps : Int32 = 0, on : Time = Time.utc) : Nil
      today = on.to_s("%F")
      terms = {customerId: "c1", issueDate: today, dueDate: today, items: [{description: "Beans", quantity: 2, unitPrice: price}], taxBps: tax_bps}
      @visitor.command("/v1/invoices/#{id}/finalize", {revision: 0, terms: terms})[0].should eq 200
    end

    def link(id : String = "i1") : String
      token(@visitor.command("/v1/invoices/#{id}/link")[1])
    end

    def token(delivery : JSON::Any) : String
      delivery["link"].as_s.split("/i#").last
    end

    def work_of(kind : String) : Array(WorkItem)
      sql = "SELECT id, org_id, kind, key, input, attempts FROM job_outbox WHERE org_id = $1 AND kind = $2 AND done_at IS NULL ORDER BY id"
      DATABASE.with_connection(&.query_all(sql, @office.org_id, kind, as: WorkItem))
    end

    def books(& : Books -> T) : T forall T
      Books.view(@office.org_id) { |books| yield books }
    end

    def invoice(id : String = "i1") : Invoice
      books(&.invoice(id)).as(Invoice)
    end

    def balance(account : String) : Int64
      sql = "SELECT COALESCE(sum(debit_cents - credit_cents), 0)::bigint FROM journal_lines WHERE org_id = $1 AND account = $2"
      DATABASE.with_connection(&.query_one(sql, @office.org_id, account, as: Int64))
    end
  end
end
