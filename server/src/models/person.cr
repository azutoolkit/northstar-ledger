module Northstar
  # Whoever left stays here, because their name is on what they did.
  # `role` is what they are called, `access` is what they may do. Agents have none: they never decide.
  value Person, id : String, name : String, role : String, kind : String, access : AccessLevel?, email : String?, left_at : Time? do
    def owner? : Bool
      left_at.nil? && (access.try(&.owner?) || false)
    end

    def approver? : Bool
      left_at.nil? && (access.try { |level| level.owner? || level.bookkeeper? } || false)
    end
  end
end
