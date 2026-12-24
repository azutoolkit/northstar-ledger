require "../db/books"
require "./letterhead"
require "./names"
require "./outcomes"

module Northstar
  # What may change of the policy. Whatever is not named stays.
  value PolicyChanges, auto_limit : Int64?, min_confidence : Int32?, dual_approval_above : Int64?, sales_tax_bps : Int32?,
    auto_post : Bool?, auto_match : Bool?, send_reminders : Bool?

  # Changes to the company itself. None of them posts anything.
  class CompanyDesk
    LONGEST_NAME = 200
    ID           = /\A[A-Za-z0-9-]{1,64}\z/
    EMAIL        = /\A[^\s@<>"',;]+@[^\s@<>"',;]+\.[^\s@<>"',;]+\z/

    def self.email?(text : String) : Bool
      text.size <= 254 && EMAIL.matches?(text)
    end

    def initialize(@books : Books, @actor_id : String)
    end

    def change(changes : PolicyChanges) : PolicyChanged
      Northstar.refuse("not_allowed", "Only an owner can change this.") unless @books.owner?(@actor_id)
      Northstar.refuse("invalid_input", "This is more or less than it can be.") unless possible?(changes)
      policy = changed(@books.policy, changes)
      @books.change_policy(policy)
      PolicyChanged.new(policy: policy)
    end

    def add_customer(typed : Customer) : CustomerAdded
      name = Names.clean(typed.name, LONGEST_NAME) || Northstar.refuse("invalid_input", "Give the customer a name, without a link.")
      Northstar.refuse("invalid_input", "This customer cannot be added again.") if !ID.matches?(typed.id) || @books.customer(typed.id)
      Northstar.refuse("invalid_input", "#{name} is a customer already.") if @books.customers.any? { |other| other.name.downcase == name.downcase }
      customer = Customer.new(id: typed.id, name: name, terms_days: terms(typed.terms_days), email: email(typed.email), address: LetterheadDesk.address(typed.address))
      @books.add_customer(customer)
      CustomerAdded.new(customer: customer)
    end

    # The name stays: invoices went out under it. Invoices already written keep their due date.
    def change_customer(id : String, terms_days : Int32, email : String?, address : String?) : CustomerChanged
      customer = @books.customer(id) || Northstar.refuse("not_found", "This customer is not in these books.")
      customer = customer.copy_with(terms_days: terms(terms_days), email: email(email), address: LetterheadDesk.address(address))
      @books.save_customer(customer)
      CustomerChanged.new(customer: customer)
    end

    private def email(typed : String?) : String?
      email = typed.try(&.strip.downcase).presence
      Northstar.refuse("invalid_input", "This is not an email address.") if email && !CompanyDesk.email?(email)
      email
    end

    private def terms(days : Int32) : Int32
      Northstar.refuse("invalid_input", "Give them between 0 and 365 days to pay.") unless 0 <= days <= 365
      days
    end

    private def possible?(changes : PolicyChanges) : Bool
      {changes.auto_limit, changes.dual_approval_above}.all? { |cents| cents.nil? || 0 <= cents <= Money::MOST } &&
        (50..100).includes?(changes.min_confidence || 50) && (0..10_000).includes?(changes.sales_tax_bps || 0)
    end

    private def changed(policy : Policy, changes : PolicyChanges) : Policy
      Policy.new(
        auto_limit: or(changes.auto_limit, policy.auto_limit),
        min_confidence: or(changes.min_confidence, policy.min_confidence),
        dual_approval_above: or(changes.dual_approval_above, policy.dual_approval_above),
        sales_tax_bps: or(changes.sales_tax_bps, policy.sales_tax_bps),
        auto_post: or(changes.auto_post, policy.auto_post),
        auto_match: or(changes.auto_match, policy.auto_match),
        send_reminders: or(changes.send_reminders, policy.send_reminders),
      )
    end

    # `||` would take a switch that is turned off for one that is not named.
    private def or(change : T?, now : T) : T forall T
      change.nil? ? now : change
    end
  end
end
