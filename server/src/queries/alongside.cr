module Northstar
  # What the same person brought in around the same time, for the limit above which two people approve.
  module Queries::Alongside
    extend self

    # Of another proposal: the same person brought it in around then, from any vendor, and it was posted. In hours, because
    # a day is not always 24 of them.
    private ALONGSIDE = <<-SQL
      other.org_id = one.org_id AND other.added_by = one.added_by AND other.id <> one.id AND other.kind IS NOT DISTINCT FROM one.kind
        AND other.status IN ('APPROVED', 'AUTO_APPLIED')
        AND other.received_at BETWEEN one.received_at - interval '720 hours' AND one.received_at + interval '720 hours'
      SQL

    # What counts together with each of some proposals: a row for every other proposal around it, or one without any.
    # `known` and `one_known` are the first bill of the other's vendor and of its own that somebody else than whoever added it
    # approved. Until there is one, only they say that the vendor is real. `same` ones, of the same vendor, always count.
    # Each vendor is looked up once: a person may have added thousands.
    COUNTED = <<-SQL
      WITH around AS MATERIALIZED (
        SELECT one.added_by, one.vendor_id AS one_vendor, other.id, other.vendor_id, other.amount_cents, other.vendor_id = one.vendor_id AS same
        FROM proposals one LEFT JOIN proposals other ON #{ALONGSIDE}
        WHERE one.org_id = $1 AND one.id = ANY($2) AND one.added_by IS NOT NULL
      ), vendor AS MATERIALIZED (
        SELECT added_by, vendor_id, (
          SELECT min(bill.id COLLATE "C") FROM proposals bill JOIN proposal_approvals given ON given.org_id = bill.org_id AND given.proposal_id = bill.id
          WHERE bill.org_id = $1 AND bill.vendor_id = named.vendor_id AND bill.kind IS NULL AND bill.status = 'APPROVED' AND given.person_id <> named.added_by
        ) AS known FROM (SELECT added_by, one_vendor AS vendor_id FROM around UNION SELECT added_by, vendor_id FROM around WHERE vendor_id IS NOT NULL) named
      )
      SELECT own.known AS one_known, around.id, around.amount_cents, around.same, vendor.known
      FROM around JOIN vendor own ON own.added_by = around.added_by AND own.vendor_id = around.one_vendor
      LEFT JOIN vendor ON vendor.added_by = around.added_by AND vendor.vendor_id = around.vendor_id
      SQL

    # Of the same vendor, and of others while nobody else has approved a bill of either.
    def sums(org_id : Int64, proposal_id : String) : {Cents, Cents}
      Queries.one(org_id, <<-SQL, [proposal_id], as: {Int64, Int64})
        SELECT COALESCE(sum(amount_cents) FILTER (WHERE same), 0)::bigint, COALESCE(sum(amount_cents) FILTER (WHERE NOT same AND known IS NULL AND one_known IS NULL), 0)::bigint
        FROM (#{COUNTED}) counted
        SQL
    end
  end
end
