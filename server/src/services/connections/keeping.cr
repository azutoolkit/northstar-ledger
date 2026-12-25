module Northstar
  # What everything that changes a connection shares. A service is asked first, with nothing locked. What came of it is
  # written afterwards, under the lock, where it is asked again whether this person may.
  module Connections::Keeping
    def initialize(@member : Member)
    end

    private def change(& : Books -> T) : T forall T
      Books.change(@member.org_id) do |books|
        check(books)
        yield books
      end
    end

    # Before anything is asked or said outside.
    private def check_now : Nil
      Books.view(@member.org_id) { |books| check(books) }
    end

    private def check(books : Books) : Nil
      Northstar.refuse("not_allowed", "Only an owner can change connections.") unless books.owner?(@member.id)
      Northstar.refuse("wrong_state", "A sample company has nothing to connect.") if books.organization.fixed_now
    end

    # Turns what a service says into something for the person who waits for it.
    private def asking(service : String, & : -> T) : T forall T
      yield
    rescue ex : Provider::Locked
      Northstar.refuse("not_connected", ex.message.to_s)
    rescue ex : Provider::Silent
      Outbox::Log.warn { ex.message }
      Northstar.refuse("service_silent", "#{Connections::NAMES[service]} did not answer. Try again in a moment.")
    end

    private def keep(service : String, keys, provider : Provider, renew_at : Time? = nil, fresh : Bool = true) : Connections::ShowResponse
      account = asking(service) { provider.account }
      write(service, keys, account, renew_at)
    rescue ex : Refusal
      # The access was given already, and nobody here is going to use it.
      if LettingGo::SERVICES.includes?(service)
        LettingGo.now(@member.org_id, LettingGo.later(@member.org_id, service, Connections.seal(@member.org_id, service, keys))) if fresh
      elsif account
        give_back(provider, service, account.id)
      end
      raise ex
    end

    # False when the service keeps it, or somebody else needs it.
    private def give_back(provider : Provider, service : String, account_id : String) : Bool
      !Connections.used?(service, account_id) && provider.revoke
    rescue ex : Provider::Silent | Provider::Locked
      Outbox::Log.warn { ex.message }
      false
    end

    private def write(service : String, keys, account : Provider::Account, renew_at : Time?) : Connections::ShowResponse
      change do |books|
        before = books.connection(service)
        check_same(before, account, service)
        check_alone(books, service)
        check_places(books, service, account)
        same = before if before && same_company?(before, account)
        # A sign-in that is over for good, with a new one in its place.
        before.try(&.sealed_keys).try { |old| LettingGo.later(books.org_id, service, old) } if same.nil? && LettingGo::SERVICES.includes?(service)
        connection = connection(books, service, account, same).copy_with(
          sealed_keys: Connections.seal(books.org_id, service, keys), renew_at: renew_at, revision: (before.try(&.revision) || 0) + 1,
        )
        # A bank that has not told all of its past still has to, also under another name.
        connection = connection.copy_with(reads_from: before.reads_from, synced_until: nil) if before && before.bank? && before.synced_until.nil?
        books.save_connection(connection)
        Connections.begin_reading(books, connection)
        Connections::ShowResponse.of(books, service)
      end
    end

    # The connection to an account, which goes on where `same` stopped.
    private def connection(books : Books, service : String, account : Provider::Account, same : Connection?) : Connection
      place = place_in(account, same)
      stays = same if still_connected?(same)
      waits = choice?(account, service) && (place.nil? || stays.nil? || stays.status.choosing? || stays.place_id != place)
      Connection.new(
        service: service, account_id: account.id, account_name: account.name, place_id: place, places: account.places || [] of Place,
        sealed_keys: nil, status: waits ? ConnectionStatus::CHOOSING : ConnectionStatus::CONNECTED, problem: nil, connected_by: @member.id,
        connected_at: books.now, began_at: same.try(&.began_at) || books.last_payout_on(service, account.id) || books.now, renew_at: nil,
        worked_at: books.now, synced_until: same.try(&.synced_until), reads_from: stays.try(&.reads_from), cursor: stays.try(&.cursor),
        balance: stays.try(&.balance), revision: 1,
      )
    end

    # For a bank, somebody always sees first from which day its lines will come.
    private def choice?(account : Provider::Account, service : String) : Bool
      (account.places.try(&.size) || 0) > 1 || BankService::NAMES.has_key?(service)
    end

    # Whoever disconnected may want another location now.
    private def still_connected?(before : Connection?) : Bool
      !before.nil? && !before.status.disconnected?
    end

    # What lies at the first account would never be paid out here.
    private def check_same(before : Connection?, account : Provider::Account, service : String) : Nil
      return if before.nil? || before.status.disconnected? || same_company?(before, account)
      # Every sign-in through Plaid is an account of its own. Which bank account it is for is chosen again.
      return if service == "plaid" && before.status.broken?
      Northstar.refuse("wrong_state", "This is another account than #{before.account_name}. Disconnect that one first.")
    end

    # At Xero an account is a person. Several may see the same company, and one may see several.
    private def same_company?(before : Connection, account : Provider::Account) : Bool
      return before.account_id == account.id unless before.service == "xero" && (company = before.place_id)
      account.places.try(&.any? { |place| place.id == company }) || false
    end

    # Two banks at once would mix two accounts in one balance. Entries go to one other place, so that it is clear which.
    private def check_alone(books : Books, service : String) : Nil
      other = books.bank_connection if BankService::NAMES.has_key?(service)
      other = books.accounting_connection if AccountingService::NAMES.has_key?(service)
      Northstar.refuse("wrong_state", "#{other.account_name} is connected already. Disconnect it first.") if other && other.service != service
    end

    # Without its subsidiaries, the same company would look like another one, and everything would go there again.
    private def check_places(books : Books, service : String, account : Provider::Account) : Nil
      return if account.places || !books.exports_to_places?(service, account.id)
      Northstar.refuse("not_connected", "#{Connections::NAMES[service]} does not show its subsidiaries any more. Check that the role may view them.")
    end

    private def place_in(account : Provider::Account, before : Connection?) : String?
      places = account.places || return
      return places.first.id if places.size == 1
      before.try(&.place_id).try { |id| id if places.any? { |place| place.id == id } }
    end
  end
end
