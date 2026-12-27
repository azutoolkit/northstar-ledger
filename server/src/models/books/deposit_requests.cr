module Northstar
  # What customers were asked to pay ahead.
  class Books
    def deposit_request(id : String) : DepositRequest?
      Records::DepositRequest.of(org_id).where(id: id).first(as: DepositRequest)
    end

    def request_paid_by(deposit : Deposit) : DepositRequest?
      Records::DepositRequest.of(org_id).where(deposit_id: deposit.id).first(as: DepositRequest)
    end

    # The number of the last one, or 0.
    def last_request_number : Int32
      Records::DepositRequest.of(org_id).query.order(number: :desc).limit(1).select(:number).first(as: Int32) || 0
    end

    def add_deposit_request(request : DepositRequest) : Nil
      Records::DepositRequest.add(
        org_id, id: request.id, number: request.number, customer_id: request.customer_id, on_date: request.on, due_date: request.due_date,
        amount_cents: request.amount, description: request.description, prepared_by: request.prepared_by, withdrawn: request.withdrawn,
        deposit_id: request.deposit_id, revision: request.revision,
      )
    end

    # Only whether it was paid or withdrawn ever changes.
    def save_deposit_request(request : DepositRequest) : Nil
      Records::DepositRequest.change(org_id).where(id: request.id).set(withdrawn: request.withdrawn, deposit_id: request.deposit_id, revision: request.revision).commit
    end
  end
end
