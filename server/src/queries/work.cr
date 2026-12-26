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

    # The same work for every company that keeps real time, unless it has it already.
    def add_for_everybody(kind : String, key : String) : Nil
      Queries.across_run(<<-SQL, kind, key)
        INSERT INTO job_outbox (org_id, kind, key, input)
        SELECT id, $1, $2, '{}' FROM organizations WHERE fixed_now IS NULL ON CONFLICT DO NOTHING
        SQL
    end

    def hurry(org_id : Int64, kind : String) : Nil
      Queries.run(org_id, "UPDATE job_outbox SET hand_over_at = now() WHERE org_id = $1 AND kind = $2 AND done_at IS NULL", kind)
    end

    def close(id : Int64) : Nil
      Queries.across_run("UPDATE job_outbox SET done_at = now() WHERE id = $1", id)
    end

    def hand_over_in(id : Int64, wait : Time::Span, attempts : Int32) : Nil
      Queries.across_run(<<-SQL, id, wait.total_seconds, attempts)
        UPDATE job_outbox SET attempts = attempts + $3, hand_over_at = now() + make_interval(secs => $2) WHERE id = $1
        SQL
    end

    # As if it had never been tried.
    def start_over_in(id : Int64, wait : Time::Span) : Nil
      Queries.across_run("UPDATE job_outbox SET attempts = 0, hand_over_at = now() + make_interval(secs => $2) WHERE id = $1", id, wait.total_seconds)
    end
  end
end
