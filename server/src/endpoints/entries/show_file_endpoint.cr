module Northstar
  struct Entries::ShowFileEndpoint
    include Azu::Endpoint(Totals::ShowRequest, FileResponse)
    humans_only!
    require_role :viewer
    summary "Every line of the journal from one day to another, as CSV"
    get "/v1/entries/file"

    def call : FileResponse
      input = show_request
      file = Entries::FileService.new(principal!.as(Member).org_id).call(Dates.read(input.from), Dates.read(input.to))
      content_type "text/csv; charset=utf-8"
      header "Cache-Control", "private, no-store"
      header "X-Content-Type-Options", "nosniff"
      header "Content-Disposition", %(attachment; filename="entries-#{input.from}-#{input.to}.csv")
      FileResponse.new(file.to_slice)
    rescue ex : Refusal
      raise RefusalResponse.of(ex)
    end
  end
end
