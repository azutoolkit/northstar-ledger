module Northstar
  # The outbox. Its times are PostgreSQL's own, which the builder cannot name.
  module Queries::Work
    extend self

    # Mails with a link for this person that nobody has written yet. One that is being written right now is waited for.
    def drop_link_mails(org_id : Int64, person_id : String) : Nil
      Queries.run(org_id, <<-SQL, person_id)
        UPDATE job_outbox SET done_at = now()
        WHERE org_id = $1 AND kind = 'mail' AND done_at IS NULL AND input @> jsonb_build_object('letter', 'link', 'personId', $2::text)
        SQL
    end
  end
end
