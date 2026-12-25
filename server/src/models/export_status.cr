module Northstar
  enum ExportStatus
    # Asked for. Until there is an answer, nobody knows whether it is there.
    SENDING
    SENT
    # The service said no, with a reason. Somebody has to do something about it.
    REFUSED
  end
end
