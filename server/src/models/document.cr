module Northstar
  value DocumentLine, description : String, amount : Cents, account : String? = nil

  # `file_id` when the original can be opened.
  value Document, name : String, lines : Array(DocumentLine), file_id : String? = nil
end
