module Northstar
  # Who signs in, before anybody knows which company it is.
  module Queries::SignIn
    extend self

    # Who has this address: whoever joined with it, or else whoever was invited last.
    def person_at(email : String) : PersonRow?
      Queries.across_one?(<<-SQL, email, as: {Int64, String}).try { |org_id, id| PersonRow.new(org_id: org_id, id: id) }
        SELECT org_id, id FROM people WHERE email = $1 AND kind = 'human' AND left_at IS NULL
        ORDER BY joined_at IS NULL, position DESC NULLS LAST, org_id DESC LIMIT 1
        SQL
    end

    # Whether somebody who has not joined yet has an address that signs in to another company.
    def address_taken?(org_id : Int64, person_id : String) : Bool
      Queries.any?(org_id, <<-SQL, person_id)
        SELECT 1 FROM people JOIN people other ON other.email = people.email AND other.joined_at IS NOT NULL AND other.left_at IS NULL
        WHERE people.org_id = $1 AND people.id = $2 AND people.joined_at IS NULL LIMIT 1
        SQL
    end

    # The way to a service somebody comes back from: which service, and what was kept for it. Of two who bring the same answer
    # at once, one gets it.
    def take_visit(org_id : Int64, digest : String, person_id : String, now : Time) : {String, String?}?
      Queries.one?(org_id, <<-SQL, digest, person_id, now, as: {String, String?})
        DELETE FROM connection_attempts WHERE org_id = $1 AND digest = $2 AND person_id = $3 AND expires_at > $4 RETURNING service, visit
        SQL
    end

    # Counts one, and answers how many there are and when that starts again.
    def count_attempt(key : String, now : Time, resets_at : Time) : {Int32, Time}
      Queries.across_one(<<-SQL, key, now, resets_at, as: {Int32, Time})
        INSERT INTO attempts (key, count, resets_at) VALUES ($1, 1, $3)
        ON CONFLICT (key) DO UPDATE SET
          count = CASE WHEN attempts.resets_at <= $2 THEN 1 ELSE LEAST(attempts.count, 1000000) + 1 END,
          resets_at = CASE WHEN attempts.resets_at <= $2 THEN $3 ELSE attempts.resets_at END
        RETURNING count, resets_at
        SQL
    end
  end
end
