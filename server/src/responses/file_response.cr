module Northstar
  # A file as it is, instead of JSON.
  struct FileResponse
    include Azu::Response

    def initialize(@bytes : Bytes)
    end

    def render
      String.new(@bytes)
    end
  end
end
