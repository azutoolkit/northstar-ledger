module Northstar
  module Inviting
    private def count_invitation : Nil
      Team.count_invitation(principal!.as(Member).org_id)
    rescue ex : Refusal
      raise RefusalResponse.of(ex)
    end
  end
end
