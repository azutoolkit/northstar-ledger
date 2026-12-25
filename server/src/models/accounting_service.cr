module Northstar
  # The accounting software that takes our entries. A company uses one at a time.
  module AccountingService
    # In the order in which they are offered.
    NAMES = {"quickbooks" => "QuickBooks", "xero" => "Xero", "netsuite" => "NetSuite"}
  end
end
