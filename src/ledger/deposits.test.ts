import { describe, expect, it } from "vitest";
import { NOW, TODAY } from "@/data/clock";
import { sampleBooks } from "@/data/seed";
import { agingOf, unexplained } from "./aging";
import type { BankLine, BankMatch } from "./bank";
import { type Books, findById } from "./books";
import type { IsoDate } from "./calendar";
import { disagreements } from "./closing";
import { type Command, applyCommand } from "./commands";
import { depositLeft } from "./deposits";
import { invoiceDue, invoiceStatus, invoiceTotal } from "./invoices";
import { balanceOf } from "./journal";
import { cents } from "./money";
import { openDepositsFor } from "./matching";
import type { Movement } from "./payouts";

const line = (id: string, amount: number, on: IsoDate = "2026-12-21"): BankLine => ({ id, on, amount: cents(amount), description: `Line ${id}`, revision: 1 });
const moved = (id: string, amount: number, more: Partial<Movement> = {}): Movement => ({ id, service: "square", kind: amount > 0 ? "PAYMENT" : "REFUND", on: "2026-12-21", amount: cents(amount), fee: cents(0), revision: 1, ...more });
const sample: Books = {
  ...sampleBooks(),
  bankLines: [...sampleBooks().bankLines, line("in", 900_00), line("back", -300_00, "2026-12-22"), line("early", -100_00, "2026-12-19"), line("large", 15_000_00), line("large-back", -12_000_00, "2026-12-23"), line("locked", 80_00, "2026-11-12")],
};
const run = (books: Books, command: Command, actorId = "elena") => applyCommand(books, command, { actorId, now: NOW });
const must = (books: Books, command: Command, actorId = "elena") => {
  const result = run(books, command, actorId);
  if (!result.ok) throw new Error(`${result.error.code}: ${result.error.message}`);
  expect(disagreements(result.value.books)).toEqual([]);
  return result.value;
};
const told = (books: Books, command: Command, actorId = "elena"): string => {
  const result = run(books, command, actorId);
  return result.ok ? "done" : result.error.message;
};
const need = <T>(item: T | undefined): T => {
  if (item === undefined) throw new Error("missing");
  return item;
};
const match = (books: Books, lineId: string, how: BankMatch): Command => ({ type: "match_bank_line", lineId, revision: need(findById(books.bankLines, lineId)).revision, match: how });
const unmatch = (books: Books, lineId: string): Command => ({ type: "unmatch_bank_line", lineId, revision: need(findById(books.bankLines, lineId)).revision });
const kept = (books: Books, lineId: string, customerId: string, amount: number) => must(books, match(books, lineId, { kind: "invoices", allocations: [], deposit: { customerId, amount: cents(amount) } })).books;

/** An invoice that this customer still owes something on. */
const owed = need(sample.invoices.find((invoice) => invoiceDue(invoice) > 100_00 && invoice.issueDate <= "2026-12-21" && invoice.payments.length === 0));
const { customerId } = owed;
const other = need(sample.customers.find(({ id }) => id !== customerId)).id;
const invoiceIn = (books: Books) => need(findById(books.invoices, owed.id));
const deposit = (books: Books) => need(books.deposits.at(-1));
const use = (books: Books, amount: number, invoiceId = owed.id): Command => ({ type: "use_deposit", depositId: deposit(books).id, revision: deposit(books).revision, invoiceId, amount: cents(amount) });

describe("a deposit at the bank", () => {
  it("is owed to the customer until it is used", () => {
    const { books, outcome } = must(sample, match(sample, "in", { kind: "invoices", allocations: [], deposit: { customerId, amount: cents(900_00) } }));
    expect(outcome.kind === "bank" && outcome.entries.map(({ lines }) => lines)).toEqual([[{ account: "1010", debit: 900_00, credit: 0 }, { account: "2300", debit: 0, credit: 900_00 }]]);
    expect(deposit(books)).toMatchObject({ customerId, amount: 900_00, on: "2026-12-21", lineId: "in" });
    expect(balanceOf(books, "2300")).toBe(900_00);
  });

  it("is what an invoice did not need", () => {
    const { books } = must(sample, match(sample, "in", { kind: "invoices", allocations: [{ invoiceId: owed.id, amount: cents(100_00) }], deposit: { customerId, amount: cents(800_00) } }));
    expect(invoiceIn(books).payments).toHaveLength(1);
    expect(deposit(books).amount).toBe(800_00);
    const undone = must(books, unmatch(books, "in")).books;
    expect(undone.balances).toMatchObject({ "2300": 0, "1010": sample.balances["1010"], "1020": sample.balances["1020"] });
    expect(deposit(undone).voided).toBe(true);
    expect(told(undone, use(undone, 100))).toBe("This deposit was taken back.");
  });

  it("comes to what the bank shows, from somebody known, and into the account", () => {
    const keepIt = (amount: number, id = customerId) => told(sample, match(sample, "in", { kind: "invoices", allocations: [], deposit: { customerId: id, amount: cents(amount) } }));
    expect(keepIt(899_99)).toBe("0.01 is left to match.");
    expect(keepIt(900_01)).toBe("This is 0.01 more than the bank received.");
    expect(keepIt(0)).toBe("The amount must be above zero.");
    expect(keepIt(900_00, "nobody")).toBe("Choose whose deposit this is.");
    expect(told(sample, match(sample, "back", { kind: "invoices", allocations: [], deposit: { customerId, amount: cents(300_00) } }))).toBe("Money going out does not pay an invoice.");
  });

  it("is booked today when its month is locked", () => {
    expect(deposit(kept(sample, "locked", customerId, 80_00)).on).toBe(TODAY);
  });
});

describe("using a deposit", () => {
  const books = kept(sample, "in", customerId, 900_00);

  it("pays part of an invoice, and can be taken back", () => {
    const used = must(books, use(books, 100_00));
    expect(used.outcome.kind === "deposit" && used.outcome.entry).toMatchObject({
      postingDate: TODAY, source: { type: "DEPOSIT", id: owed.id }, lines: [{ account: "2300", debit: 100_00, credit: 0 }, { account: "1020", debit: 0, credit: 100_00 }],
    });
    expect(invoiceDue(invoiceIn(used.books))).toBe(invoiceDue(owed) - 100_00);
    expect(["Partly paid", "Overdue"]).toContain(invoiceStatus(invoiceIn(used.books), TODAY));
    expect(depositLeft(deposit(used.books))).toBe(800_00);
    const [one] = deposit(used.books).uses;
    const back = must(used.books, { type: "take_back_deposit_use", depositId: deposit(used.books).id, revision: deposit(used.books).revision, useId: need(one).id }).books;
    expect(invoiceIn(back)).toEqual({ ...owed, revision: owed.revision + 2 });
    expect(balanceOf(back, "2300")).toBe(900_00);
  });

  it("is in the report of who owes what", () => {
    const after = must(books, use(books, 100_00)).books;
    const aging = agingOf(after, "receivables", TODAY);
    expect(unexplained(aging)).toBe(0);
    expect(aging.documents.find(({ id }) => id === owed.id)?.left).toBe(invoiceDue(owed) - 100_00);
  });

  it("goes over two invoices, never beyond what is left", () => {
    const terms = { customerId, issueDate: TODAY, dueDate: TODAY, taxBps: 0, items: [{ description: "Beans", quantity: 1, unitPrice: cents(850_00) }] };
    const second = must(books, { type: "finalize_invoice", invoiceId: "second", revision: 0, terms }).books;
    const first = must(second, use(second, 100_00)).books;
    expect(told(first, use(first, 800_01, "second"))).toBe("Only 800.00 is left of this deposit.");
    const both = must(first, use(first, 800_00, "second")).books;
    expect(depositLeft(deposit(both))).toBe(0);
    expect(told(both, use(both, 1, "second"))).toBe("Only 0.00 is left of this deposit.");
  });

  it("is only for the invoices of its customer, and what they still owe", () => {
    const foreign = kept(sample, "in", other, 900_00);
    expect(told(foreign, use(foreign, 100))).toBe("This deposit is from another customer.");
    const large = kept(sample, "large", customerId, 15_000_00);
    expect(told(large, use(large, invoiceDue(owed) + 1))).toMatch(/is still owed\.$/);
    expect(told(books, use(books, 0))).toBe("The amount must be above zero.");
    expect(told(books, { ...use(books, 100), revision: 9 } as Command)).toBe("This deposit changed while you were looking. Review it again.");
    expect(told(books, use(books, 100, need(sample.invoices.find(({ state }) => state === "DRAFT")).id))).toBe("This invoice is not open.");
  });

  it("keeps the deposit at the bank and the invoice in the books", () => {
    const used = must(books, use(books, 100_00)).books;
    expect(told(used, unmatch(used, "in"))).toBe("This deposit is used on an invoice. Take that back first.");
    expect(told(used, { type: "void_invoice", invoiceId: owed.id, revision: invoiceIn(used).revision })).toBe("A deposit is used on this invoice. Take that back first.");
    const entry = need(used.journal.at(-1));
    expect(told(used, { type: "reverse", entryId: entry.id })).toBe("Correct this from its invoice.");
  });

  it("pays an invoice in full, which is then paid", () => {
    const large = kept(sample, "large", customerId, 15_000_00);
    const after = must(large, use(large, invoiceDue(owed))).books;
    expect(invoiceStatus(invoiceIn(after), TODAY)).toBe("Paid");
    expect(invoiceTotal(invoiceIn(after))).toBe(invoiceTotal(owed));
  });
});

describe("paying a deposit back", () => {
  const books = kept(sample, "in", customerId, 900_00);
  const back = (from: Books, lineId: string, amount: number): Command => match(from, lineId, { kind: "paid_back", allocations: [{ depositId: deposit(from).id, amount: cents(amount) }] });

  it("takes it out of the bank, and undoing brings it back", () => {
    const { books: after, outcome } = must(books, back(books, "back", 300_00));
    expect(outcome.kind === "bank" && outcome.entries.map(({ lines }) => lines)).toEqual([[{ account: "2300", debit: 300_00, credit: 0 }, { account: "1010", debit: 0, credit: 300_00 }]]);
    expect(depositLeft(deposit(after))).toBe(600_00);
    expect(told(after, unmatch(after, "in"))).toBe("Some of this deposit was paid back. Take that back first.");
    expect(depositLeft(deposit(must(after, unmatch(after, "back")).books))).toBe(900_00);
  });

  it("is possible for money that came in a month that was locked before anybody said what it was", () => {
    const late = kept(sample, "locked", customerId, 80_00);
    expect(deposit(late)).toMatchObject({ cameOn: "2026-11-12", on: "2026-12-24", owedOn: "2026-12-24" });
    const gone = { ...late, bankLines: [...late.bankLines, line("soon", -80_00, "2026-12-02"), line("before", -80_00, "2026-11-11")] };
    expect(openDepositsFor(gone, line("soon", -80_00, "2026-12-02"))).toHaveLength(1);
    expect(told(gone, back(gone, "before", 80_00))).toBe("This deposit came after this money left.");
    const { books: after, outcome } = must(gone, back(gone, "soon", 80_00));
    // Not on the 2nd: the books owe it since the 24th only.
    expect(outcome.kind === "bank" && outcome.entries.map(({ postingDate }) => postingDate)).toEqual(["2026-12-24"]);
    expect(depositLeft(deposit(after))).toBe(0);
  });

  it("is posted after a use of it was taken back, so 2300 is never below zero", () => {
    const used = must(books, { type: "use_deposit", depositId: deposit(books).id, revision: 1, invoiceId: books.invoices.find((one) => one.customerId === customerId && one.state === "ISSUED" && invoiceDue(one) > 0)?.id ?? "", amount: cents(1_00) }).books;
    const again = must(used, { type: "take_back_deposit_use", depositId: deposit(used).id, revision: 2, useId: deposit(used).uses[0]?.id ?? "" }).books;
    expect(deposit(again)).toMatchObject({ on: "2026-12-21", owedOn: "2026-12-24" });
    const { outcome } = must(again, back(again, "back", 300_00));
    expect(outcome.kind === "bank" && outcome.entries.map(({ postingDate }) => postingDate)).toEqual(["2026-12-24"]);
  });

  it("does not come before the deposit, nor above what is left", () => {
    expect(told(books, back(books, "early", 100_00))).toBe("This deposit came after this money left.");
    expect(told(books, back(books, "back", 299_00))).toBe("1.00 is left to match.");
    const used = must(books, use(books, 100_00)).books;
    const more = kept(used, "large", customerId, 15_000_00);
    const first = need(more.deposits[0]);
    expect(told(more, match(more, "large-back", { kind: "paid_back", allocations: [{ depositId: first.id, amount: cents(12_000_00) }] }))).toBe("Only 800.00 is left of this deposit. Take back what was used of it first.");
    expect(told(books, match(books, "large", { kind: "paid_back", allocations: [] }))).toBe("Money coming in does not pay a deposit back.");
  });

  it("is for an owner above the limit, however it is cut up", () => {
    const large = kept(sample, "large", customerId, 15_000_00);
    expect(told(large, back(large, "large-back", 12_000_00), "tom")).toBe("Above 10,000.00, only an owner may do this.");
    const some = { ...large, bankLines: [...large.bankLines, line("one", -9_000_00, "2026-12-22"), line("two", -2_000_00, "2026-12-22")] };
    const first = must(some, back(some, "one", 9_000_00), "tom").books;
    expect(told(first, back(first, "two", 2_000_00), "tom")).toBe("Above 10,000.00, only an owner may do this.");
  });
});

describe("a deposit at a service", () => {
  const start: Books = { ...sample, movements: [moved("came", 200_00), moved("odd", 50_00)] };
  const say = (books: Books, movementId: string, how: Extract<Command, { type: "post_movement" }>["how"]): Command => ({ type: "post_movement", movementId, revision: need(findById(books.movements, movementId)).revision, how });
  const reopen = (books: Books, movementId: string): Command => ({ type: "reopen_movement", movementId, revision: need(findById(books.movements, movementId)).revision });

  it("is money nobody asked for, until somebody says whose it is", () => {
    expect(told(start, say(start, "came", { kind: "deposit" }))).toBe("Choose whose deposit this is.");
    const { books, outcome } = must(start, say(start, "came", { kind: "deposit", customerId }));
    expect(outcome.kind === "movement" && outcome.entry.lines).toEqual([{ account: "1030", debit: 200_00, credit: 0 }, { account: "2300", debit: 0, credit: 200_00 }]);
    expect(findById(books.movements, "came")).toMatchObject({ depositId: deposit(books).id, posted: { to: "deposit" } });
    const again = must(books, reopen(books, "came")).books;
    expect(deposit(again).voided).toBe(true);
    expect(findById(again.movements, "came")).toEqual({ ...moved("came", 200_00), revision: 3 });
  });

  it("goes down with what the service gave back, unless it is used", () => {
    const books = must(start, say(start, "came", { kind: "deposit", customerId })).books;
    const refund = { ...books, movements: [...books.movements, moved("back", -150_00, { depositId: deposit(books).id })] };
    const after = must(refund, say(refund, "back", { kind: "deposit" })).books;
    expect(depositLeft(deposit(after))).toBe(50_00);
    expect(told(after, reopen(after, "came"))).toBe("Some of this deposit was paid back. Take that back first.");
    const again = must(after, reopen(after, "back")).books;
    expect(depositLeft(deposit(again))).toBe(200_00);
    expect(findById(again.movements, "back")?.depositId).toBe(deposit(books).id);
    const used = must(refund, use(refund, 100_00)).books;
    expect(told(used, say(used, "back", { kind: "deposit" }))).toBe("Only 100.00 is left of this deposit. Take back what was used of it first.");
    expect(told(start, say({ ...start, movements: [moved("odd", 50_00)] }, "odd", { kind: "return" }))).toBe("Only money given back on an invoice is a return. Choose an account.");
  });
});
