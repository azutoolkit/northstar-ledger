require "./command_endpoint"

module Northstar
  # For what mails something to a customer.
  module SendingEndpoint
    macro included
      include CommandEndpoint
    end

    private def count_mail : Nil
      Delivering.count_mail(principal!.as(Member).org_id)
    rescue ex : Refusal
      raise RefusalResponse.of(ex)
    end
  end
end
