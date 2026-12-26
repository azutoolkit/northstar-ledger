require "./finding"

module Northstar
  # Mails a customer their statement as a PDF. Nothing sends one by itself.
  class CustomerStatements::SendService
    include CommandService
    include CustomerStatements::Finding

    def call(customer_id : String, from : Day, to : Day, email : String, message : String) : DeliveryResponse
      statement = Books::CustomerAccount.read(@books, customer(customer_id).id, from, to)
      Northstar.refuse("wrong_state", "Nothing was owed and nothing happened in these days, so there is nothing to send.") if statement.empty?
      email, text = addressed(email, message)
      put_in_the_mail("statement", CustomerMail.new(
        id: "mail-#{Random::Secure.hex(8)}", invoice_id: nil, request_id: nil, customer_id: customer_id, from_date: statement.from, to_date: statement.to,
        email: email, message: text, sent_by: @actor_id, asked_at: @books.now, status: "WAITING",
      ))
      sent_to(customer_id)
    end
  end
end
