module Northstar
  # What a company is made of, whoever makes it.
  module Companies
    extend self

    LONGEST_NAME = 80

    def add_chart(org_id : Int64, accounts : Array(Account) = Chart::SYSTEM) : Nil
      rows = accounts.map do |account|
        {code: account.code, name: account.name, category: account.category, normal_side: account.normal_side, purpose: account.purpose.try(&.to_s), retired: account.retired || false}
      end
      Records::Account.add_all(org_id, rows)
    end

    # Whether the address signs in somewhere else is not said here: whoever invites could ask about anybody.
    def add_person(org_id : Int64, name : String, email : String, access : AccessLevel) : String
      email = email.strip.downcase
      Northstar.refuse("invalid_input", "This is not an email address.") unless Contact.email?(email)
      # It is printed in a mail to an address somebody typed.
      name = Names.clean(name, LONGEST_NAME) || Northstar.refuse("invalid_input", "Give their name, up to #{LONGEST_NAME} characters and without a link.")
      here = Records::Person.of(org_id).query.select(:id).where(email: email, kind: "human", left_at: nil).first(as: String)
      Northstar.refuse("email_taken", "Somebody here has this address already.") if here
      id = "person-#{Random::Secure.hex(6)}"
      Records::Person.add(org_id, id: id, name: name, role: access.to_s.capitalize, kind: "human", access: access.to_s, email: email)
      id
    end
  end
end
