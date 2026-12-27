require "./concerns/of_company"

module Northstar
  # Mails asked for by a person: a document or an account for a customer.
  class Records::CustomerMail
    include CQL::ActiveRecord::Model({Int64, String})
    db_context DATABASE, :customer_mails, primary_key: [:org_id, :id]

    property org_id : Int64
    property id : String
    property invoice_id : String?
    property request_id : String?
    property customer_id : String?
    property from_date : Time?
    property to_date : Time?
    property email : String
    property message : String?
    property sent_by : String
    property asked_at : Time
    property status : String
    property position : Int64?

    include OfCompany
  end
end
