module Northstar
  # Chooses a password. Every open session of this person ends. Answers a new one, unless a code is needed too: the
  # link proves who reads the mail, and not who holds the phone.
  # Whoever offers this to strangers counts them first, with `Links::ShowService`.
  class Links::UseService
    def call(token : String, password : String) : String?
      # Hashing is slow, so nobody gets it done without a link.
      Northstar.refuse("link_gone", Links::GONE) unless Links.find(token)
      # Before the link is spent, so a weak password can be corrected.
      digest = Passwords.digest(password)
      DATABASE.transaction do
        link = Links.take(token)
        Northstar.refuse("link_gone", Links::GONE) unless link && Access.person(link.org_id, link.person_id)
        join(link)
        Records::Login.put(link.org_id, [{person_id: link.person_id, password_digest: digest}], by: [:person_id], update: [:password_digest])
        Access.end_all(link.org_id, link.person_id)
        Access.issue(link.org_id, link.person_id) unless Accounts.login(link.org_id, link.person_id).try(&.totp_secret)
      end
    end

    # From here on the address is theirs. Only whoever reads its mail learns that it was taken.
    # Of two who do this at once with one address, the unique index `person_email_once` lets one through.
    private def join(link : LinkRow) : Nil
      taken = Queries::SignIn.address_taken?(link.org_id, link.person_id)
      Northstar.refuse("email_taken", "This address already signs in to another company. Ask to be invited with another one.") if taken
      Records::Person.change(link.org_id).set(joined_at: Azu::Clock.now).where(id: link.person_id, joined_at: nil).commit
    end
  end
end
