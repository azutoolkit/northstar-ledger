require "./plaid"

module Northstar
  # Pays vendors from money that lies at Plaid, and moves money there. The amounts of Plaid are decimal numbers in dollars.
  # Only for the one company of whoever runs Northstar, because the money there belongs to the Plaid account of the server.
  module Connections::PlaidTransfer
    extend self

    # How much Plaid tells at once.
    EVENTS = 500
    LISTED =  25
    # Of a key, and of what a bank statement has room for.
    KEY_SIZE  = 50
    TEXT_SIZE = 10

    # One of a vendor's bank accounts, as Plaid knows it.
    record Payee, access : String, account : String do
      include JSON::Serializable
    end

    # `sweep` is money between the bank and Plaid, `transfer` a payment.
    record Event, id : Int64, kind : String, transfer_id : String?, sweep_id : String?, reason : String?

    # As our books count: above zero went to Plaid.
    record Moved, id : String, on : Day, amount : Cents, status : String, description : String? do
      def failed? : Bool
        status.in?("failed", "returned")
      end

      # It can be paid out now. Before, Plaid holds it for some days.
      def arrived? : Bool
        status == "funds_available"
      end
    end

    # What Plaid says to a payment before it is made: an `id` to make it with, or why not. `short` when it is only for want of money.
    record Permission, id : String?, reason : String?, short : Bool = false

    def for?(org_id : Int64) : Bool
      Azu::Env.fetch?("PLAID_TRANSFER_COMPANY") == org_id.to_s && Plaid.app? != nil
    end

    # Asking twice makes two of them at Plaid, which does no harm.
    def payee(account : BankAccount) : Payee
      answer = ask("/transfer/migrate_account", {
        account_number: account.number, routing_number: account.routing, account_type: account.kind.to_s.downcase,
      })
      Payee.new(answer["access_token"].as_s, answer["account_id"].as_s)
    end

    # The same key gets the same permission. It moves no money, and ends after an hour.
    def permission(payee : Payee, holder : String, business : Bool, amount : Cents, key : String) : Permission
      answer = ask("/transfer/authorization/create", {
        access_token: payee.access, account_id: payee.account, type: "credit", network: "ach", amount: decimal(amount),
        ach_class: business ? "ccd" : "ppd", user: {legal_name: holder}, idempotency_key: key,
      })["authorization"]
      return Permission.new(answer["id"].as_s, nil) if answer["decision"].as_s == "approved"
      code = answer.dig?("decision_rationale", "code").try(&.as_s?) || answer["decision"].as_s
      Permission.new(nil, WHY[code]? || "Plaid did not allow this payment (#{code}).", short: code == "NSF")
    end

    WHY = {
      "RISK"                   => "Plaid finds this payment too risky.",
      "TRANSFER_LIMIT_REACHED" => "This is more than Plaid lets you send. Ask Plaid for a higher limit, or pay in smaller parts.",
      "user_action_required"   => "Plaid cannot check the vendor's account.",
    }

    # Makes the payment. The same permission always gets the same one, whatever happens to the answer.
    def send(payee : Payee, permission_id : String, amount : Cents, description : String, mark : String) : String
      ask("/transfer/create", {
        access_token: payee.access, account_id: payee.account, authorization_id: permission_id, amount: decimal(amount),
        description: description, metadata: {northstar: mark},
      })["transfer"]["id"].as_s
    end

    # The payment made with a permission, if there is one.
    def sent_with(permission_id : String, since : Time) : String?
      listed("/transfer/list", "transfers", since) { |one| return one["id"].as_s if one["authorization_id"]?.try(&.as_s?) == permission_id }
      nil
    end

    # Moves money from the bank to Plaid. The same key does it once.
    def deposit(amount : Cents, description : String, key : String) : Moved
      moved(ask("/transfer/ledger/deposit", {amount: decimal(amount), description: description, idempotency_key: key, network: "ach"})["sweep"])
    end

    def deposited(amount : Cents, description : String, since : Time) : Moved?
      listed("/transfer/sweep/list", "sweeps", since) do |one|
        return moved(one) if one["description"]?.try(&.as_s?) == description && one["amount"]?.try(&.as_s?) && -cents(one["amount"]) == amount
      end
      nil
    end

    # Nil for one that came to nothing.
    def sweep(id : String) : Moved?
      found = ask("/transfer/sweep/get", {sweep_id: id})["sweep"]
      moved(found) if found["amount"]?.try(&.as_s?)
    end

    # What can be paid out now.
    def available : Cents
      cents(ask("/transfer/ledger/get", NamedTuple.new)["balance"]["available"])
    end

    # What happened after an event, and whether there is more.
    def events(after : Int64) : {Array(Event), Bool}
      answer = ask("/transfer/event/sync", {after_id: after, count: EVENTS})
      events = answer["transfer_events"].as_a.map do |one|
        Event.new(one["event_id"].as_i64, one["event_type"].as_s, one["transfer_id"]?.try(&.as_s?).presence, one["sweep_id"]?.try(&.as_s?).presence, reason(one))
      end
      {events, answer["has_more"]?.try(&.as_bool?) || false}
    end

    private def reason(event : JSON::Any) : String?
      found = event["failure_reason"]?.try(&.as_h?) || return
      text = found["description"]?.try(&.as_s?).presence || found["ach_return_code"]?.try(&.as_s?).presence
      CsvText.plain(text, 200) if text
    end

    # From an hour before, because our clock may be ahead of theirs.
    private def listed(path : String, name : String, since : Time, & : JSON::Any ->) : Nil
      offset = 0
      loop do
        page = ask(path, {start_date: (since - 1.hour).to_rfc3339, count: LISTED, offset: offset})[name].as_a
        page.each { |one| yield one }
        return if page.size < LISTED
        offset += page.size
      end
    end

    private def moved(one : JSON::Any) : Moved
      Moved.new(
        id: one["id"].as_s, on: Dates.of(Time.parse_rfc3339(one["created"].as_s)), amount: -cents(one["amount"]),
        status: one["status"]?.try(&.as_s?) || "pending", description: one["description"]?.try(&.as_s?),
      )
    end

    private def decimal(amount : Cents) : String
      "#{amount // 100}.#{(amount % 100).to_s.rjust(2, '0')}"
    end

    private def cents(amount : JSON::Any) : Cents
      found = /\A(-?)(\d{1,13})(?:\.(\d{1,2}))?\z/.match(amount.as_s) || raise Provider::Silent.new("Plaid sent an amount that is none")
      size = found[2].to_i64 * 100 + (found[3]?.try(&.ljust(2, '0').to_i64) || 0_i64)
      found[1] == "-" ? -size : size
    end

    NO_ACCESS = "ITEM_ERROR"

    # A vendor's account has nobody who could sign in again, so there a bank problem is a plain no.
    private def ask(path : String, body) : JSON::Any
      Plaid.ask(path, body)
    rescue Provider::Locked
      raise Plaid::Refused.new(NO_ACCESS)
    end
  end
end
