module Northstar
  struct Policies::UpdateRequest
    include Azu::Request
    @[JSON::Field(key: "autoLimit")]
    getter auto_limit : Int64?
    @[JSON::Field(key: "minConfidence")]
    getter min_confidence : Int32?
    @[JSON::Field(key: "dualApprovalAbove")]
    getter dual_approval_above : Int64?
    @[JSON::Field(key: "salesTaxBps")]
    getter sales_tax_bps : Int32?
    @[JSON::Field(key: "autoPost")]
    getter auto_post : Bool?
    @[JSON::Field(key: "autoMatch")]
    getter auto_match : Bool?
    @[JSON::Field(key: "sendReminders")]
    getter send_reminders : Bool?

    def changes : PolicyChanges
      PolicyChanges.new(auto_limit: auto_limit, min_confidence: min_confidence, dual_approval_above: dual_approval_above,
        sales_tax_bps: sales_tax_bps, auto_post: auto_post, auto_match: auto_match, send_reminders: send_reminders)
    end
  end
end
