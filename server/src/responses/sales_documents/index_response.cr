module Northstar
  # `can_read` is whether files can be read here at all: without a key for the reader nobody is asked for one.
  value SalesDocuments::IndexResponse, can_read : Bool, documents : Array(SalesDocument)
end
