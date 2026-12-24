module Northstar
  # Matches new bank lines that have one possible answer and nothing left over. Everything else waits for a person.
  module BankMatching
    extend self

    KIND  = "match"
    AGENT = "agent-bank"
    # Lines looked at in one go. The company's books are locked meanwhile, so it is few.
    BATCH = 50

    # Belongs in the transaction that adds the lines.
    def ask(books : Books, after : Int64 = 0_i64) : Nil
      Outbox.add(books.org_id, KIND, "match-#{Random::Secure.hex(8)}", {after: after}) if books.policy.auto_match
    end

    def perform(item : WorkItem) : Nil
      Books.change(item.org_id) do |books|
        next unless books.policy.auto_match
        lines = books.new_bank_lines(after: item.input["after"].as_i64, limit: BATCH)
        waiting, payouts = books.waiting_items, books.waiting_payouts
        lines.each do |row|
          line = books.bank_line(row.id) || next
          case only = Matching.exact(line, waiting, payouts, books)
          in ClearingItem then waiting.delete(only) if match(books, line, ClearingMatch.new([only.id], accept_fee: false))
          in Payout       then payouts.delete(only) if match(books, line, PayoutMatch.new(only.id))
          in Nil          then next
          end
        end
        ask(books, after: lines.last.position) if lines.size == BATCH
      end
    end

    # Matches in the name of the agent, and keeps what was done and why. False when a person has to look.
    def match(books : Books, line : BankLine, how : BankMatch) : Bool
      agent = books.agent(AGENT).id
      DATABASE.transaction do
        made = BankLines::MatchService.new(books, agent, books.now).call(line.id, line.revision, how)
        command = {do: "match automatically", with: {lineId: line.id, revision: line.revision, how: how}}
        books.add_receipt("#{Commands::OnceService::AUTOMATIC}#{line.id}-r#{line.revision}", Receipt.new(actor_id: agent, command: JSON.parse(command.to_json), outcome: JSON.parse(made.to_json)))
      end
      true
    rescue ex : Refusal
      Outbox::Log.info { "Bank line #{line.id} was left for a person: #{ex.message}" }
      false
    end
  end
end
