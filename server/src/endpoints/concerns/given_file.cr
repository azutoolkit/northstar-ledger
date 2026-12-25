module Northstar
  # A file somebody sent to a company, shown as it came. Whoever wrote it is a stranger: it runs nothing and reaches nothing.
  module GivenFile
    private def show_file(content : IncomingDocuments::Content?) : FileResponse
      raise RefusalResponse.of(HTTP::Status::NOT_FOUND, "not_found", "This document does not exist.") unless content
      content_type content.media_type
      header "Cache-Control", "private, no-store"
      header "Content-Security-Policy", "sandbox; default-src 'none'"
      header "X-Content-Type-Options", "nosniff"
      FileResponse.new(content.bytes)
    end
  end
end
