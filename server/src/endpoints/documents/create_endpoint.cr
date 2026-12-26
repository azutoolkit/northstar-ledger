require "base64"

module Northstar
  struct Documents::CreateEndpoint
    include Azu::Endpoint(Documents::CreateRequest, Azu::Response::Json(Documents::ChangeResponse))
    include CommandEndpoint
    # Base64 is a third longer than what it holds.
    max_body_size 14_680_064
    summary "Add a bill to be read and proposed"
    post "/v1/documents"

    @chart : Chart?

    def call : Azu::Response::Json(Documents::ChangeResponse)
      input = create_request
      facts = input.bill.try { |bill| checked(bill) }
      content = facts ? IncomingDocuments::Content.new("application/json", facts.to_json.to_slice) : file(input)
      name = Documents::BillAnswer.clean(input.name)
      # The command is kept for good, and the file is kept already: its digest is enough to tell a repeat.
      perform({name: name, digest: content.digest}, Documents::ChangeResponse) do |books, actor, _now|
        Documents::ChangeResponse.new(document: IncomingDocuments.new(books).add(name, content, facts, actor))
      end
    end

    private def file(input : Documents::CreateRequest) : IncomingDocuments::Content
      bytes = Base64.decode(input.content || "")
      refuse("too_large", "Choose a file of at most 10 MB.") if bytes.size > IncomingDocuments::MAX_BYTES
      content = IncomingDocuments::Content.of(bytes) || refuse("not_a_bill", "Choose a PDF, a PNG or a JPEG.")
      refuse("reading_not_set_up", "Reading files is not set up yet, so a bill cannot be added this way.") unless Documents::BillReader.current
      content
    rescue Base64::Error
      refuse("not_a_bill", "The file did not arrive whole. Try again.")
    end

    private def checked(bill : BillFacts) : BillFacts
      clean = bill.copy_with(
        vendor: Documents::BillAnswer.clean(bill.vendor), number: Documents::BillAnswer.clean(bill.number), summary: Documents::BillAnswer.clean(bill.summary),
        lines: bill.lines.map { |line| line.copy_with(description: Documents::BillAnswer.clean(line.description), account: known(line.account)) },
        purchase_order: bill.purchase_order.try { |order| Documents::BillAnswer.clean(order) },
        bank_last4: bill.bank_last4.try { |digits| digits.matches?(/\A[0-9]{4}\z/) ? digits : refuse("invalid_input", "bankLast4 is four digits.") },
        account: known(bill.account),
      )
      whole = Documents::BillAnswer.checked(clean)
      return whole.copy_with(vendor_id: nil) unless whole.typed
      Documents::TypedBill.checked(whole, chart, whole.vendor_id.try { |id| Books.view(principal!.as(Member).org_id, &.vendor(id)) })
    rescue ex : Documents::BillReader::Unusable
      refuse("invalid_input", ex.message.to_s)
    rescue ex : Refusal
      raise RefusalResponse.of(ex)
    end

    private def chart : Chart
      @chart ||= Books.view(principal!.as(Member).org_id, &.chart)
    end

    private def known(account : String?) : String?
      account.try { |code| chart.find?(code) ? code : refuse("invalid_input", "There is no such account.") }
    end

    private def refuse(code : String, message : String) : NoReturn
      raise RefusalResponse.of(HTTP::Status::UNPROCESSABLE_ENTITY, code, message)
    end
  end
end
