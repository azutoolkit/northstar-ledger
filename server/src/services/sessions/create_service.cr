module Northstar
  # Signs somebody in. Answers to strangers never say whether an email has an account.
  class Sessions::CreateService
    TRIES_PER_EMAIL = 10
    # What all addresses together may try for one email. Few would let a stranger keep its owner out.
    TRIES_FROM_ANYWHERE = 100
    # What one customer of an internet provider may hold, which is many addresses (a /48 of IPv6).
    TRIES_PER_NETWORK = 30
    NOT_RIGHT         = "The email or the password is not right."

    # Answers the token of a new session. `browser`: one this person signed in with before (`KnownBrowser`). It has a count
    # of its own, so nobody who guesses elsewhere can use up its tries.
    def call(email : String, password : String, code : String?, address : String, network : String? = nil, browser : String? = nil) : String
      email = Accounts.plain(email)
      Attempts.count("address", address, Accounts.tries_per_address)
      if browser
        Attempts.count("sign-in", "#{email} browser #{browser}", TRIES_PER_EMAIL)
      else
        Attempts.count("sign-in", "#{email} #{address}", TRIES_PER_EMAIL)
        Attempts.count("sign-in", "#{email} #{network}", TRIES_PER_NETWORK) if network
        Attempts.count("sign-in", email, TRIES_FROM_ANYWHERE)
      end
      login = login_of(email)
      right = Passwords.right?(password, login.try(&.password_digest))
      Northstar.refuse("not_right", NOT_RIGHT) unless login && right
      # Only somebody with the password gets here, so this locks out nobody else's guesses.
      TwoSteps::CheckService.new(login).call(code)
      if browser
        Attempts.forget("sign-in", "#{email} browser #{browser}")
      else
        Attempts.forget("sign-in", "#{email} #{address}")
        Attempts.forget("sign-in", "#{email} #{network}") if network
        Attempts.forget("sign-in", email)
      end
      Accounts.while_unchanged(login) { Access.issue(login.org_id, login.person_id) }
    end

    private def login_of(email : String) : LoginRow?
      Accounts.person_at(email).try { |found| Accounts.login(found.org_id, found.id) }
    end
  end
end
