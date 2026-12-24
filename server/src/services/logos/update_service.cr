require "../letterheads/changing"
require "digest/sha256"

module Northstar
  # Changes the picture on invoices, or takes it away.
  class Logos::UpdateService
    include CommandService
    include Letterheads::Changing

    LARGEST_LOGO = 150_000
    WIDEST_LOGO  =   2_000

    def call(picture : Bytes) : Letterheads::UpdateResponse
      check_owner
      Northstar.refuse("invalid_input", "This picture is too large.") if picture.size > LARGEST_LOGO
      check_picture(picture) unless picture.empty?
      @books.save_logo(picture)
      # A new picture has a new address, so no browser goes on showing the old one.
      save @books.letterhead.copy_with(logo: picture.empty? ? nil : "/v1/logos/#{Digest::SHA256.hexdigest(picture)[0, 16]}")
    end

    private def check_picture(picture : Bytes) : Nil
      jpeg = Jpeg.of(picture)
      Northstar.refuse("invalid_input", "This is not a picture that can be used.") unless jpeg && {jpeg.width, jpeg.height}.max <= WIDEST_LOGO
    end
  end
end
