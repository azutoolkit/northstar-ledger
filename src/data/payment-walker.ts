import { type Books, amountDue } from "@/ledger/books";
import type { Command } from "@/ledger/commands";
import { returnable, suggestMatch } from "@/ledger/matching";
import { cents } from "@/ledger/money";
import { TODAY } from "./clock";
import { payableBills } from "./payment-books";
import { Walker } from "./walker";

/** Also thinks of things to do to payments: preparing, releasing, sending, and those that came back. */
export class PaymentWalker extends Walker {
  private runs = 0;

  private prepare(books: Books): Command {
    this.runs += 1;
    const payable = payableBills(books);
    const owed = books.bills.filter((bill) => amountDue(bill) > 0);
    const bills = Array.from({ length: this.pick([0, 1, 1, 2, 2, 3]) }, () => this.pick(payable.length > 0 && this.chance(0.75) ? payable : this.chance(0.7) ? owed : books.bills));
    return {
      type: "prepare_payments",
      runId: this.chance(0.12) ? "run-one" : `walk-run-${this.runs}`,
      way: this.chance(0.3) ? "PLAID" : "FILE",
      payments: bills.map((bill) => {
        const due = Math.max(amountDue(bill), 1);
        return { billId: this.chance(0.05) ? "gone" : bill.id, revision: this.revision(bill), amount: cents(this.pick([due, due, Math.ceil(due / 3), Math.ceil(due / 7), due + 1, 0])) };
      }),
    };
  }

  private onRun(books: Books): Command {
    const open = books.paymentRuns.filter(({ status }) => status === "PREPARED" || status === "RELEASED");
    const half = open.find(({ status, releases }) => status === "PREPARED" && releases.length > 0);
    const run = half && this.chance(0.7) ? half : this.pick(open.length > 0 && this.chance(0.7) ? open : books.paymentRuns);
    const on = { runId: this.chance(0.03) ? "gone" : run.id, revision: this.revision(run) };
    if (this.chance(run.status === "CANCELLED" ? 0.6 : 0.15)) return { type: "cancel_payments", ...on };
    if (run.status === "PREPARED" ? this.chance(0.9) : this.chance(0.1)) return { type: "release_payments", ...on };
    return { type: "confirm_file", ...on, on: this.pick([TODAY, TODAY, TODAY, "2026-12-25", "2026-12-20"] as const) };
  }

  /** The lines the payments caused, which chance alone would seldom find. */
  private onTheirLines(books: Books): Command {
    const line = this.pick(books.bankLines.filter(({ id }) => id === "bank-back" || /^bank-(earlier|several|one|.*-(plaid|bank))$/.test(id)));
    const on = { lineId: line.id, revision: this.revision(line) };
    if (line.match) return { type: "unmatch_bank_line", ...on };
    const back = (this.chance(0.7) ? returnable(books, line)[0] : undefined) ?? (this.chance(0.5) ? books.billPayments.find(({ returnedOn }) => returnedOn) : undefined) ?? this.pick(books.billPayments.filter(({ via, bankLineId }) => (via !== "PLAID" && bankLineId === undefined) || this.chance(0.4)));
    const match = this.chance(0.6) ? suggestMatch(books, line)?.match : undefined;
    return { type: "match_bank_line", ...on, match: match ?? { kind: "returned", paymentId: this.chance(0.05) ? "gone" : back.id } };
  }

  override next(books: Books): Command {
    if (this.chance(0.15)) return this.prepare(books);
    if (this.chance(0.3)) return this.onRun(books);
    if (this.chance(0.25)) return this.onTheirLines(books);
    if (this.chance(0.12)) {
      const payment = this.pick(books.billPayments.slice(-12));
      return { type: "mark_card_payment", billId: payment.billId, paymentId: payment.id, byCard: this.chance(0.75) };
    }
    const other = super.next(books);
    // Another limit would leave few payments that need two people.
    return other.type === "change_policy" ? this.onRun(books) : other;
  }
}
