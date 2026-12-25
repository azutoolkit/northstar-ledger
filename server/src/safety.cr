require "./db/grants"

module Northstar
  # What has to be true before anything starts. Whoever forgets a setting should hear about it here, and not from a
  # visitor who found the door open.
  module Safety
    extend self

    class Unsafe < Exception
    end

    def check_server(host : String) : Nil
      check_services
      return check_database if Azu.strict_environment?
      refuse "Only this machine may reach a server that is being developed, and HOST is #{host}. Set CRYSTAL_ENV=production, or HOST=127.0.0.1." unless local?(host)
      check_address
    end

    def check_worker : Nil
      check_services
      return check_address unless Azu.strict_environment?
      check_database
      redis = URI.parse(Azu::Env.fetch("REDIS_URL", ""))
      unless redis.password.presence || redis.scheme == "unix"
        refuse "REDIS_URL needs a password. Whoever can write to Redis decides what the worker does next."
      end
      check_mail
      check_links
    end

    # Mails carry links that let somebody in, so they lead to the real address, and nobody on the way can read them.
    def check_links : Nil
      return if !Azu.strict_environment? || URI.parse(Azu::Env.fetch("NORTHSTAR_URL", "")).scheme == "https"
      refuse "Set NORTHSTAR_URL to the https:// address people open. The links in mails start with it."
    end

    # A mail that is only logged is lost, and one without a sender is never sent.
    private def check_mail : Nil
      if Azu::Mail.config.transport.is_a?(Azu::Mail::Transport::Log | Azu::Mail::Transport::Memory)
        refuse "Set MAIL_URL to a mail server. Without one, reminders and invitations would be lost."
      end
      refuse "Set MAIL_FROM to the address mails come from." unless Azu::Env.fetch?("MAIL_FROM")
    end

    # Play money must not reach real books, and customers must not be sent to pay at another address.
    private def check_services : Nil
      check_payer
      return unless Azu.strict_environment?
      wrong = Connections::NAMES.keys.map { |service| "#{service.upcase}_URL" }.find { |name| Azu::Env.fetch?(name) }
      refuse "Remove #{wrong}. It is for tests." if wrong
      return unless Connections.sandbox? || Azu::Env.fetch("SQUARE_APP_ID", "").starts_with?("sandbox-")
      refuse "This is production, and PAYMENTS_SANDBOX or SQUARE_APP_ID is for play money. Remove it."
    end

    # A company nobody pays for would only be found out when the first payment does not leave.
    private def check_payer : Nil
      company = Azu::Env.fetch?("PLAID_TRANSFER_COMPANY") || return
      refuse "PLAID_TRANSFER_COMPANY is the number of a company, not #{company}. `northstar companies` lists them." unless company.matches?(/\A[1-9][0-9]{0,17}\z/)
      refuse "PLAID_TRANSFER_COMPANY needs PLAID_CLIENT_ID and PLAID_SECRET." unless Connections::Plaid.app?
    end

    # Somebody who sends people to a real address means it, and forgot to say so.
    private def check_address : Nil
      address = Azu::Env.fetch("NORTHSTAR_URL", "http://localhost")
      return if local?(URI.parse(address).hostname.to_s)
      refuse "NORTHSTAR_URL is #{address}, but CRYSTAL_ENV is not production. Cookies and secrets are not safe like that."
    end

    private def check_database : Nil
      return unless Grants.unguarded?
      refuse "DATABASE_URL names a role that owns the tables or is a superuser, so it could switch off what guards the ledger. " \
             "Use a role of its own, and put the owner's address into MIGRATION_DATABASE_URL for `northstar migrate`."
    end

    private def local?(host : String) : Bool
      host.in?("localhost", "::1", "[::1]") || host.matches?(/\A127\.[0-9]+\.[0-9]+\.[0-9]+\z/)
    end

    private def refuse(reason : String) : NoReturn
      raise Unsafe.new(reason)
    end
  end
end
