module Northstar
  # Sends a link if there is somebody to send it to. Answers to strangers never say whether an email has an account.
  class PasswordResets::CreateService
    MAILS_PER_EMAIL     =  3
    MAILS_FROM_ANYWHERE = 10
    MAILS_PER_NETWORK   =  5

    def call(email : String, address : String, network : String? = nil, browser : String? = nil) : Nil
      email = Accounts.plain(email)
      Attempts.count("address", address, Accounts.tries_per_address)
      if browser
        Attempts.count("forgot", "#{email} browser #{browser}", MAILS_PER_EMAIL)
      else
        Attempts.count("forgot", "#{email} #{address}", MAILS_PER_EMAIL)
        Attempts.count("forgot", "#{email} #{network}", MAILS_PER_NETWORK) if network
        Attempts.count("forgot", email, MAILS_FROM_ANYWHERE)
      end
      # Looking and writing take time only for a known address, so nobody waits for them.
      spawn(name: "forgot") do
        Accounts.person_at(email).try { |person| Accounts.send_link(person.org_id, person.id) }
      rescue ex
        Log.error(exception: ex) { "A link that was asked for was not sent" }
      end
    end
  end
end
