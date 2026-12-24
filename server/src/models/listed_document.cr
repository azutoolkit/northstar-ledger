module Northstar
  # A row of a list from the old books, as far as it could be read. A person fills in the rest.
  value ListedDocument, party : String, email : String?, number : String, issued : String?, due_date : String?, due : Cents?
end
