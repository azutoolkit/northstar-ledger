require "./refresh_service"

module Northstar
  # Makes accounts there for those of ours that have none, and matches them. The list is read first, so that doing it twice
  # makes nothing twice.
  class Exports::CreateAccountsService < Exports::RefreshService
    def call(codes : Array(String)) : Exports::ShowResponse
      connection = connected
      chart = Books.view(@member.org_id, &.chart)
      wanted = codes.uniq.map { |code| chart.find?(code) || Northstar.refuse("invalid_input", "There is no account #{code}.") }
      refused = nil
      choices = asking(connection.service) do
        provider = Connections.accounting(@member.org_id, connection)
        Northstar.refuse("wrong_state", "Accounts in #{Connections::NAMES[connection.service]} have to be made there.") unless provider.creates?
        before = provider.accounts
        begin
          wanted.each { |account| provider.create(account) unless made(before, account) }
        rescue ex : Connections::AccountingProvider::Refused
          refused = ex.message
        end
        provider.accounts
      end
      read(connection, choices)
      match(wanted, connection)
      Northstar.refuse("not_connected", "#{Connections::NAMES[connection.service]} did not make an account: #{refused}") if refused
      Books.view(@member.org_id) { |books| Exports::ShowService.new(books).call }
    end

    private def made(choices : Array(OutsideAccount), account : Account) : OutsideAccount?
      choices.find { |choice| choice.name.downcase == Connections::AccountingProvider.name(account).downcase && choice.fits?(account) }
    end

    # Whatever somebody chose meanwhile stays.
    private def match(wanted : Array(Account), connection : Connection) : Nil
      change do |books|
        export = books.export_of(connection) || next
        matched = books.export_accounts(export)
        wanted.each do |account|
          next if matched[account.code]? || books.chart.find?(account.code).nil?
          made(export.choices, account).try { |choice| books.save_export_account(export, account.code, choice.id) }
        end
        books.save_export(export.copy_with(revision: export.revision + 1))
      end
    end
  end
end
