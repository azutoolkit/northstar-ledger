require "../db/snapshot"
require "./command_endpoint"
require "./requests"

module Northstar::Http
  # What every endpoint that only looks at the books shares. Whose books these are comes from the session alone.
  module ReadingEndpoint
    macro included
      humans_only!
      require_role :viewer
    end

    private def read(& : Int64 -> T) : Azu::Response::Json(T) forall T
      header "Cache-Control", "no-store"
      Azu::Response::Json(T).new(yield principal!.as(Member).org_id)
    rescue ex : Refusal
      raise Http.error(ex)
    end
  end

  struct ShowBooksEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Snapshot))
    include ReadingEndpoint
    summary "The part of the caller's books that matters now, with every account's balance"
    get "/v1/books"

    def call : Azu::Response::Json(Snapshot)
      read { |org_id| SnapshotReader.read(org_id) }
    end
  end

  struct ShowActivityEndpoint
    include Azu::Endpoint(NoInput, Azu::Response::Json(Array(MonthActivity)))
    include ReadingEndpoint
    summary "What went through each revenue and expense account in this month and the five before, debits less credits"
    get "/v1/activity"

    def call : Azu::Response::Json(Array(MonthActivity))
      read { |org_id| SnapshotReader.activity(org_id) }
    end
  end

  struct TotalsRequest
    include Azu::Request
    getter from : String = ""
    getter to : String = ""
  end

  struct ShowTotalsEndpoint
    include Azu::Endpoint(TotalsRequest, Azu::Response::Json(SpanTotals))
    include ReadingEndpoint
    summary "What went through every account from one day to another, and what was there before. The statements are made of it"
    get "/v1/totals"

    def call : Azu::Response::Json(SpanTotals)
      input = totals_request
      read do |org_id|
        from, to = day(input.from), day(input.to)
        Northstar.refuse("invalid_input", "The first day is after the last.") if from > to
        SnapshotReader.totals(org_id, from, to)
      end
    end

    private def day(text : String) : Day
      Dates::WIRE.parse(text).tap { |day| raise ArgumentError.new unless Dates::WIRE.format(day) == text && day.year >= 1900 }
    rescue Time::Format::Error | ArgumentError
      Northstar.refuse("invalid_input", "Give two days, written like 2026-12-24.")
    end
  end

  # A page of a list. `after` is the `next` of the page before.
  struct ListRequest
    include Azu::Request
    getter after : String?
    getter account : String?
    getter show : String?
  end

  {% for list in [
                   {name: "Entries", path: "entries", what: "Entries, or those that touch one account", kind: "Journal"},
                   {name: "Bills", path: "bills", what: "Bills, or only the paid ones with `show=paid`", kind: "Bills"},
                   {name: "Invoices", path: "invoices", what: "Invoices and drafts", kind: "Invoices"},
                   {name: "BankLines", path: "bank-lines", what: "Bank lines that are matched", kind: "BankLines"},
                 ] %}
    struct List{{ list[:name].id }}Endpoint
      include Azu::Endpoint(ListRequest, Azu::Response::Json(HistoryPage))
      include ReadingEndpoint
      summary "{{ list[:what].id }}, newest first, 50 at a time"
      get "/v1/{{ list[:path].id }}"

      def call : Azu::Response::Json(HistoryPage)
        input = list_request
        read { |org_id| SnapshotReader.page(org_id, history(input), input.after.try { |after| Place.parse(after) }) }
      end

      private def history(input : ListRequest) : History
        {% if list[:name] == "Entries" %}
          account = input.account
          Northstar.refuse("invalid_input", "There is no such account.") if account && !Chart::BY_CODE.has_key?(account)
          History.entries(account)
        {% elsif list[:name] == "Bills" %}
          Northstar.refuse("invalid_input", "Show all bills, or the paid ones.") unless input.show.in?(nil, "all", "paid")
          History.bills(paid: input.show == "paid")
        {% else %}
          History.{{ list[:kind].id.underscore }}
        {% end %}
      end
    end
  {% end %}

  {% for one in [
                  {name: "Entry", path: "entries", what: "One entry", kind: "Journal"},
                  {name: "Bill", path: "bills", what: "One bill", kind: "Bills"},
                  {name: "Invoice", path: "invoices", what: "One invoice", kind: "Invoices"},
                  {name: "BankLine", path: "bank-lines", what: "One bank line", kind: "BankLines"},
                  {name: "Proposal", path: "proposals", what: "One proposed bill", kind: "Proposals"},
                ] %}
    struct Show{{ one[:name].id }}Endpoint
      include Azu::Endpoint(NoInput, Azu::Response::Json(Slice))
      include ReadingEndpoint
      summary "{{ one[:what].id }}, with everything that belongs to it"
      get "/v1/{{ one[:path].id }}/:id"

      def call : Azu::Response::Json(Slice)
        read { |org_id| SnapshotReader.one(org_id, Selection::List::{{ one[:kind].id }}, params["id"]) }
      end
    end
  {% end %}

  struct SearchRequest
    include Azu::Request
    getter q : String = ""
  end

  struct SearchEndpoint
    include Azu::Endpoint(SearchRequest, Azu::Response::Json(Slice))
    include ReadingEndpoint
    summary "The newest few of everything that mentions a text of two characters or more. It is sent in the body, because addresses end up in logs"
    post "/v1/search"

    def call : Azu::Response::Json(Slice)
      text = search_request.q
      read { |org_id| SnapshotReader.search(org_id, text) }
    end
  end
end
