require "./changing"

module Northstar
  # What a company's invoices look like, and how to pay them. The interface has the same rules in `src/ledger/letterhead.ts`.
  class Letterheads::UpdateService
    include CommandService
    include Letterheads::Changing

    COLORS       = %w[#18181b #1d4ed8 #4338ca #6d28d9 #be185d #b91c1c #92400e #15803d #0f766e]
    INSTRUCTIONS = {8, 600}

    # What is nil stays, and an empty text takes away what was there.
    def call(color : String?, address : String?, instructions : String?) : Letterheads::UpdateResponse
      check_owner
      now = @books.letterhead
      Northstar.refuse("invalid_input", "Choose one of the colors.") if color && !COLORS.includes?(color)
      save now.copy_with(
        color: color || now.color,
        address: address ? Contact.address(address) : now.address,
        instructions: instructions ? instructions(instructions) : now.instructions,
      )
    end

    private def instructions(text : String) : String?
      clean = Names.lines(text, *INSTRUCTIONS)
      Northstar.refuse("invalid_input", "Payment instructions have up to #{INSTRUCTIONS[0]} lines and #{INSTRUCTIONS[1]} characters.") unless clean
      clean.presence
    end
  end
end
