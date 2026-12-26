module Northstar
  # What was paid to vendors in a year, by the day of each payment. What the bank shows, and nobody had written down before, was paid
  # on the bank's day, even if its month was locked by then and it is posted to a later one. One that was taken back or came back does not count.
  # `src/ledger/vendor-tax.ts` in the interface does the same.
  module Books::VendorPaid
    extend self

    # What forms are often for: rent, and the work of somebody who is not an employee.
    ASKING = {"5020", "5040", "5070", "5080"}

    PAID_ON = "COALESCE(line.on_date, payment.on_date)"

    # No payment is posted before the bank's day, so the first condition only spares looking at older ones.
    PAID = <<-SQL
      FROM bill_payments payment JOIN bills bill ON bill.org_id = payment.org_id AND bill.id = payment.bill_id
      LEFT JOIN bank_lines line ON line.org_id = payment.org_id AND line.id = payment.bank_line_id AND line.match #>> '{how,kind}' = 'bills'
      WHERE payment.org_id = $1 AND payment.on_date >= make_date($2::int, 1, 1) AND #{PAID_ON} BETWEEN make_date($2::int, 1, 1) AND make_date($2::int, 12, 31)
        AND payment.reversal_id IS NULL AND payment.returned_on IS NULL
      SQL

    # Nobody knows what a bill from before these books was for, so it asks.
    TOTALS = <<-SQL
      WITH parts AS (
        SELECT bill.vendor_id, payment.amount_cents AS paid, CASE WHEN payment.by_card THEN payment.amount_cents ELSE 0 END AS by_card, 0 AS refunded,
          COALESCE(bill.opening, FALSE) OR EXISTS (
            SELECT 1 FROM jsonb_array_elements_text($3::text::jsonb) asking
            WHERE CASE WHEN bill.split IS NULL THEN asking = bill.account ELSE EXISTS (SELECT 1 FROM jsonb_array_elements(bill.split) part WHERE part ->> 'account' = asking) END
          ) AS asks
        #{PAID}
        UNION ALL
        SELECT credit.vendor_id, 0, 0, refund.amount_cents, FALSE
        FROM vendor_credit_refunds refund JOIN vendor_credits credit ON credit.org_id = refund.org_id AND credit.id = refund.credit_id
          JOIN bank_lines line ON line.org_id = refund.org_id AND line.id = refund.line_id
        WHERE refund.org_id = $1 AND line.on_date BETWEEN make_date($2::int, 1, 1) AND make_date($2::int, 12, 31) AND refund.reversal_id IS NULL
      )
      SELECT vendor_id, SUM(paid)::bigint, SUM(by_card)::bigint, SUM(refunded)::bigint, BOOL_OR(asks) FROM parts GROUP BY vendor_id ORDER BY vendor_id COLLATE "C"
      SQL

    PAYMENTS = <<-SQL
      SELECT payment.id, payment.bill_id, bill.number, #{PAID_ON} AS on_date, payment.amount_cents, payment.via, payment.by_card
      #{PAID} AND bill.vendor_id = $3
      ORDER BY #{PAID_ON}, payment.id COLLATE "C"
      SQL

    # From how much in a year a vendor gets a form. The amount follows prices from 2027 on.
    def limit(year : Int32) : Cents
      return 60_000_i64 if year <= 2025
      year == 2026 ? 200_000_i64 : 210_000_i64
    end

    def totals(org_id : Int64, year : Int32) : VendorTotals
      check(year)
      asking = Books.view(org_id, &.chart).map(&.code).select { |code| code.in?(ASKING) || (Chart.own?(code) && Chart.category(code) == "Expense") }
      vendors = DATABASE.with_connection(&.query_all(TOTALS, org_id, year, asking.to_a.to_json, as: {String, Int64, Int64, Int64, Bool}))
      VendorTotals.new(year: year, vendors: vendors.map do |vendor_id, paid, by_card, refunded, asks|
        VendorTotal.new(vendor_id: vendor_id, paid: paid, by_card: by_card, refunded: refunded, asks: asks)
      end)
    end

    def payments(org_id : Int64, vendor_id : String, year : Int32) : VendorPayments
      check(year)
      payments = DATABASE.with_connection(&.query_all(PAYMENTS, org_id, year, vendor_id, as: VendorPayment))
      VendorPayments.new(vendor_id: vendor_id, payments: payments)
    end

    private def check(year : Int32) : Nil
      Northstar.refuse("invalid_input", "Choose a year.") unless year.in?(2000..2100)
    end
  end
end
