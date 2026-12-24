import { describe, expect, it } from "vitest";
import type { BankMatch } from "@/ledger/bank";
import { clearingItems, sizeOf } from "@/ledger/bank";
import type { Books } from "@/ledger/books";
import { type Command, applyCommand } from "@/ledger/commands";
import { type Invoice, type InvoiceTerms, invoiceDue } from "@/ledger/invoices";
import { suggestMatch } from "@/ledger/matching";
import { cents } from "@/ledger/money";
import { assess } from "@/ledger/policy";
import { NOW, TODAY } from "./clock";
import { callFor } from "./http-client";
import { sampleBooks } from "./seed";

/**
 * The server has the same rules, written in Crystal. These files hold it to them: the sample company it hands out, and
 * walks through it with what this side answered at each step. `npx vitest run -u` writes them after a rule changes, and
 * the server's specs then fail until it follows.
 */
const SAMPLE = "../../server/src/db/sample_books.json";
const WALKS = "../../server/spec/fixtures/walks.json";

const WALK_COUNT = 18;
const STEPS = 60;
const JUDGE_EVERY = 10;

/** Small and repeatable (mulberry32). */
function randomFrom(seed: number): () => number {
  let state = seed;
  return () => {
    state = (state + 0x6d2b79f5) | 0;
    let mixed = Math.imul(state ^ (state >>> 15), 1 | state);
    mixed = (mixed + Math.imul(mixed ^ (mixed >>> 7), 61 | mixed)) ^ mixed;
    return ((mixed ^ (mixed >>> 14)) >>> 0) / 4_294_967_296;
  };
}

class Walker {
  private readonly random: () => number;
  private drafts = 0;

  constructor(seed: number) {
    this.random = randomFrom(seed);
  }

  private chance = (of: number): boolean => this.random() < of;

  private pick<T>(items: readonly T[]): T {
    const item = items[Math.floor(this.random() * items.length)];
    if (item === undefined) throw new Error("Nothing to pick from");
    return item;
  }

  /** Mostly the current revision, now and then an old one. */
  private revision = (thing: { readonly revision: number }): number => (this.chance(0.05) ? thing.revision + 1 : thing.revision);

  private amountUpTo = (most: number): number => (this.chance(0.4) ? most : Math.floor(this.random() * most * 1.1));

  private terms(books: Books): InvoiceTerms {
    return {
      customerId: this.chance(0.04) ? "nobody" : this.pick(books.customers).id,
      issueDate: this.pick(["2026-12-10", TODAY, TODAY, "2026-11-20", "2026-12-28"] as const),
      dueDate: this.pick(["2026-12-20", "2027-01-23", "2027-01-23", "2026-12-01"] as const),
      items: Array.from({ length: Math.floor(this.random() * 4) }, () => ({
        description: this.pick(["Whole bean, 5 lb", " Grinder service ", "Cold brew kegs", "  "]),
        quantity: this.pick([1, 3, 12, 40, 0]),
        unitPrice: cents(this.pick([1, 333, 1_850, 24_999, 9_999_999_999])),
      })),
      taxBps: this.pick([0, books.policy.salesTaxBps, books.policy.salesTaxBps, 1]),
    };
  }

  private onProposal(books: Books): Command {
    const pending = books.proposals.filter((proposal) => proposal.status === "PENDING");
    const proposal = this.pick(pending.length > 0 && this.chance(0.75) ? pending : books.proposals);
    const revision = this.revision(proposal);
    const proposalId = this.chance(0.02) ? "gone" : proposal.id;
    const roll = this.random();
    if (roll < 0.15) return { type: "reject", proposalId, revision, reason: this.pick(["Wrong company", "  Not ours ", " "]) };
    if (roll < 0.35) return { type: "undo", proposalId, revision };
    const terms = this.chance(0.4)
      ? {
          amount: cents(this.pick([proposal.amount, 0, 12_345, 5_000_01])),
          account: this.pick([proposal.account, proposal.account, "5010", "1040", "2010"] as const),
          postingDate: this.pick([proposal.postingDate, TODAY, "2026-12-03", "2026-11-03"] as const),
          dueDate: proposal.dueDate,
        }
      : undefined;
    return { type: "approve", proposalId, revision, ...(terms ? { terms } : {}), ...(this.chance(0.4) ? { bankVerified: true } : {}) };
  }

  private onInvoice(books: Books): Command {
    if (this.chance(0.25)) {
      this.drafts += 1;
      const type = this.pick(["save_invoice", "finalize_invoice"] as const);
      return { type, invoiceId: `walk-${this.drafts}`, revision: 0, terms: this.terms(books) };
    }
    const invoice: Invoice = this.pick(books.invoices);
    const on = { invoiceId: invoice.id, revision: this.revision(invoice) };
    const due = Math.max(invoiceDue(invoice), 1);
    switch (this.pick(["save", "finalize", "pay", "pay", "take_back", "credit", "credit", "void", "write_off"] as const)) {
      case "save":
        return { type: "save_invoice", ...on, terms: this.terms(books) };
      case "finalize":
        return { type: "finalize_invoice", ...on, terms: this.chance(0.5) ? termsOf(invoice) : this.terms(books) };
      case "pay":
        return { type: "record_payment", ...on, amount: cents(this.amountUpTo(due)), on: this.pick([TODAY, TODAY, "2026-12-15", "2026-11-28", "2026-12-26"] as const) };
      case "take_back":
        return { type: "reverse_payment", ...on, paymentId: invoice.payments.length > 0 ? this.pick(invoice.payments).id : "none" };
      case "credit":
        return { type: "credit_invoice", ...on, amount: cents(this.amountUpTo(due)), reason: this.pick(["Damaged in transit", " "]) };
      case "void":
        return { type: "void_invoice", ...on };
      case "write_off": {
        // Few invoices are late, so chance alone would hardly ever find one.
        const late = books.invoices.find((candidate) => candidate.dueDate < TODAY && invoiceDue(candidate) > 0);
        const target = late && this.chance(0.5) ? late : invoice;
        return { type: "write_off_invoice", invoiceId: target.id, revision: this.revision(target) };
      }
    }
  }

  private onBank(books: Books): Command {
    const line = this.pick(books.bankLines);
    const on = { lineId: this.chance(0.02) ? "gone" : line.id, revision: this.revision(line) };
    if (line.match ? this.chance(0.8) : this.chance(0.05)) return { type: "unmatch_bank_line", ...on };
    return { type: "match_bank_line", ...on, match: this.match(books, line) };
  }

  private match(books: Books, line: Books["bankLines"][number]): BankMatch {
    const suggested = suggestMatch(books, line);
    if (suggested && this.chance(0.5)) return suggested.match;
    const items = clearingItems(books);
    switch (this.pick(["clearing", "invoices", "account"] as const)) {
      case "clearing":
        return { kind: "clearing", itemIds: Array.from({ length: Math.floor(this.random() * 3) }, () => this.pick(items).id), acceptFee: this.chance(0.5) };
      case "invoices": {
        const [first, second] = [this.pick(books.invoices), this.pick(books.invoices)];
        const amount = Math.min(sizeOf(line), Math.max(invoiceDue(first), 1));
        const rest = sizeOf(line) - amount;
        const one = [{ invoiceId: first.id, amount: cents(amount) }];
        return { kind: "invoices", allocations: rest > 0 && this.chance(0.7) ? [...one, { invoiceId: second.id, amount: cents(rest) }] : one };
      }
      case "account":
        return { kind: "account", account: this.pick(["5100", "5020", "4010", "3010", "1020", "2010"] as const) };
    }
  }

  next(books: Books): Command {
    const roll = this.random();
    if (roll < 0.3) return this.onProposal(books);
    if (roll < 0.32) return { type: "lock_month", start: this.pick(["2026-12-01", "2026-11-01", "2026-01-01"] as const) };
    if (roll < 0.33) return { type: "change_policy", changes: this.pick([{ autoLimit: cents(50_00) }, { minConfidence: 101 }, { dualApprovalAbove: cents(5_000_00), salesTaxBps: 725 }, { autoPost: false, autoMatch: true }] as const) };
    if (roll < 0.34) return { type: "add_customer", customer: { id: `c-new-${Math.floor(this.random() * 9)}`, name: this.pick(["Harbor Inn ", "Halcyon Hotel Group", "Mill Bakery", " "]), termsDays: this.pick([14, 30, 400]), ...(this.chance(0.5) ? { email: this.pick(["Pay@Harbor.example", "nobody"]) } : {}) } };
    if (roll < 0.37) return { type: "reverse", entryId: this.chance(0.05) ? "je-0" : this.pick(books.journal).id };
    if (roll < 0.7) return this.onInvoice(books);
    return this.onBank(books);
  }

  actor = (): string => this.pick(["elena", "tom"]);
}

const termsOf = ({ customerId, issueDate, dueDate, items, taxBps }: Invoice): InvoiceTerms => ({ customerId, issueDate, dueDate, items, taxBps });

/** Only what differs from the start, so the file stays small enough to read. */
function changes(from: Books, to: Books) {
  const before = new Map<string, string>();
  for (const list of LISTS) for (const item of from[list]) before.set(`${list}/${item.id}`, JSON.stringify(item));
  const policy = JSON.stringify(from.policy) === JSON.stringify(to.policy) ? {} : { policy: to.policy };
  return { ...policy, ...Object.fromEntries(LISTS.map((list) => [list, to[list].filter((item) => before.get(`${list}/${item.id}`) !== JSON.stringify(item))])) };
}
const LISTS = ["vendors", "journal", "bills", "proposals", "invoices", "bankLines", "cardBatches", "billPayments", "customers"] as const;

/** What may happen by itself: how each bill is judged, and what each bank line is taken for. */
function judge(books: Books) {
  return {
    proposals: books.proposals.map((proposal) => {
      const { tier, confidence, approvalsRequired, stops, signals } = assess(books, proposal);
      return { id: proposal.id, tier, confidence, approvalsRequired, stops: stops.map(({ kind }) => kind), passed: signals.filter(({ passed }) => passed).map(({ id }) => id) };
    }),
    bankLines: books.bankLines.map((line) => {
      const suggestion = suggestMatch(books, line);
      return { id: line.id, ...(suggestion ? { suggestion } : {}) };
    }),
  };
}

function walk(seed: number) {
  const start = sampleBooks();
  const walker = new Walker(seed);
  let books = start;
  const steps = Array.from({ length: STEPS }, (_, index) => {
    const actor = walker.actor();
    const command = walker.next(books);
    const applied = applyCommand(books, command, { actorId: actor, now: NOW });
    if (applied.ok) books = applied.value.books;
    const judged = index % JUDGE_EVERY === 0 ? { judged: judge(books) } : {};
    return { actor, type: command.type, ...callFor(command), ...(applied.ok ? { outcome: applied.value.outcome } : { error: applied.error }), ...judged };
  });
  return { seed, steps, changes: changes(start, books) };
}

describe("what the server is held to", () => {
  it("the sample company", async () => {
    await expect(`${JSON.stringify(sampleBooks(), null, 1)}\n`).toMatchFileSnapshot(SAMPLE);
  });

  it("walks that reach every command, done and refused", async () => {
    const walks = Array.from({ length: WALK_COUNT }, (_, index) => walk(index + 1));
    const steps = walks.flatMap((each) => each.steps);
    const reached = (did: boolean) => new Set(steps.filter((step) => "outcome" in step === did).map((step) => step.type));
    expect([...reached(true)].sort()).toEqual([
      "add_customer", "approve", "change_policy", "credit_invoice", "finalize_invoice", "match_bank_line", "record_payment", "reject", "reverse", "reverse_payment",
      "save_invoice", "undo", "unmatch_bank_line", "void_invoice", "write_off_invoice",
    ]);
    const codes = new Set(steps.flatMap((step) => ("error" in step ? [step.error.code] : [])));
    expect([...codes].sort()).toEqual([
      "already_decided", "bank_unverified", "duplicate_bill", "invalid_input", "not_allowed", "not_found", "not_reversible", "overpaid", "period_closed",
      "same_approver", "stale", "unbalanced", "wrong_state",
    ]);
    const judged = steps.flatMap((step) => ("judged" in step && step.judged ? [step.judged] : []));
    expect(new Set(judged.flatMap(({ proposals }) => proposals.map(({ tier }) => tier)))).toEqual(new Set([1, 2, 3]));
    const suggested = judged.flatMap(({ bankLines }) => bankLines.flatMap((line) => ("suggestion" in line && line.suggestion ? [line.suggestion] : [])));
    expect(new Set(suggested.map(({ match }) => match.kind))).toEqual(new Set(["clearing", "invoices", "account"]));
    expect(new Set(suggested.map(({ isExact }) => isExact))).toEqual(new Set([true, false]));
    await expect(`${JSON.stringify({ walks })}\n`).toMatchFileSnapshot(WALKS);
  });
});
