import type { BankMatch } from "@/ledger/bank";
import type { Books } from "@/ledger/books";
import type { Command } from "@/ledger/commands";
import { suggestMatch } from "@/ledger/matching";
import { Walker } from "./walker";

/** Also thinks of things to do to payouts, and to money that moved at a service. */
export class ServiceWalker extends Walker {
  private onMovement(books: Books): Command {
    // Few are at the bank, so chance alone would hardly ever try to take one of those back.
    const atBank = books.movements.filter(({ posted, bankLineId }) => posted && bankLineId);
    const movement = this.pick(atBank.length > 0 && this.chance(0.2) ? atBank : books.movements);
    const on = { movementId: this.chance(0.03) ? "gone" : movement.id, revision: this.revision(movement) };
    if (movement.posted ? this.chance(0.7) : this.chance(0.05)) return { type: "reopen_movement", ...on };
    if (this.chance(movement.depositId || movement.requestId ? 0.8 : 0.15)) {
      const asked = books.depositRequests.find(({ id }) => id === movement.requestId);
      if (asked && this.chance(0.7)) return { type: "post_movement", ...on, how: { kind: "deposit", customerId: asked.customerId } };
      return { type: "post_movement", ...on, how: { kind: "deposit", ...(this.chance(0.9) ? { customerId: this.chance(0.05) ? "nobody" : this.pick(books.customers).id } : {}) } };
    }
    const account = this.pick(["4010", "4020", "5030", "2100", "3010", "1030"] as const);
    return { type: "post_movement", ...on, how: this.chance(movement.invoiceId ? 0.7 : 0.1) ? { kind: "return" } : { kind: "account", account } };
  }

  private onPayout(books: Books): Command {
    const passed = books.payouts.filter(({ passedOn }) => passedOn);
    const payout = this.pick(passed.length > 0 && this.chance(0.6) ? passed : books.payouts);
    const own = books.bankLines.find((line) => line.id === `bank-${payout.id}`);
    const line = own && this.chance(0.85) ? own : this.pick(books.bankLines);
    const on = { lineId: line.id, revision: this.revision(line) };
    if (line.match ? this.chance(0.8) : this.chance(0.05)) return { type: "unmatch_bank_line", ...on };
    const held = books.invoices.flatMap(({ payments }) => payments.filter(({ service, bankLineId }) => service && !bankLineId));
    if (held.length > 0 && line.amount > 0 && this.chance(0.1)) {
      return { type: "match_bank_line", ...on, match: { kind: "clearing", itemIds: [this.pick(held).id], acceptFee: true } };
    }
    const taken = books.payouts.find(({ bankLineId }) => bankLineId);
    if (taken && this.chance(0.1)) return { type: "match_bank_line", ...on, match: { kind: "payout", payoutId: taken.id } };
    const match: BankMatch = { kind: "payout", payoutId: this.chance(0.03) ? "gone" : payout.id };
    return { type: "match_bank_line", ...on, match: this.chance(0.3) ? (suggestMatch(books, line)?.match ?? match) : match };
  }

  private onPayment(books: Books): Command {
    const paid = books.invoices.filter(({ payments }) => payments.some(({ service }) => service));
    const invoice = this.pick(paid.length > 0 ? paid : books.invoices);
    return { type: "reverse_payment", invoiceId: invoice.id, revision: this.revision(invoice), paymentId: invoice.payments[0]?.id ?? "none" };
  }

  override next(books: Books): Command {
    if (this.chance(0.25)) return this.onMovement(books);
    if (this.chance(0.4)) return this.onPayout(books);
    if (this.chance(0.15)) return this.onDeposit(books);
    if (this.chance(0.05)) return this.onPayment(books);
    return super.next(books);
  }
}
