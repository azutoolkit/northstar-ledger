module Northstar
  # What customers are paying online right now.
  class Books
    def checkout(id : String) : Checkout?
      Records::Checkout.of(org_id).where(id: id).first(as: Checkout)
    end

    # Those that have not come to an end.
    def open_checkouts(document : SentDocument? = nil, service : String? = nil) : Array(Checkout)
      open = Records::Checkout.of(org_id).order(position: :asc).where(status: [CheckoutStatus::STARTING, CheckoutStatus::OPEN, CheckoutStatus::PENDING].map(&.to_s))
      open = open.where(invoice_id: document.invoice_id, request_id: document.request_id) if document
      open = open.where(service: service) if service
      open.all(as: Checkout)
    end

    # Those that were given up, for looking at them once more.
    def ended_checkouts(service : String, since : Time) : Array(Checkout)
      Records::Checkout.of(org_id).order(position: :asc).where(service: service, status: CheckoutStatus::ENDED.to_s).all(as: Checkout).select { |one| one.outside_id && one.started_at > since }
    end

    def add_checkout(checkout : Checkout) : Nil
      Records::Checkout.add(
        org_id, id: checkout.id, invoice_id: checkout.invoice_id, request_id: checkout.request_id, service: checkout.service, amount_cents: checkout.amount,
        status: checkout.status.to_s, outside_id: checkout.outside_id, link_id: checkout.link_id, address: checkout.address,
        started_at: checkout.started_at,
      )
    end

    def save_checkout(checkout : Checkout) : Nil
      Records::Checkout.change(org_id).where(id: checkout.id)
        .set(status: checkout.status.to_s, outside_id: checkout.outside_id, link_id: checkout.link_id, address: checkout.address).commit
    end
  end
end
