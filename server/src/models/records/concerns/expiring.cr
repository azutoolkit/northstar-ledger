module Northstar
  module Records
    # Rows that end by themselves, in every company.
    module Expiring
      macro included
        def self.remove_expired(now : Time) : Nil
          schema.delete.from(table).where("expires_at <= ?", now).commit
        end
      end
    end
  end
end
