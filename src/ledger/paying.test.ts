import { describe, expect, it } from "vitest";
import { NOW, TODAY } from "@/data/clock";
import { sampleBooks } from "@/data/seed";
import { type BankLine, waitingItems } from "./bank";
import { type Books, amountDue, billStatus, findById } from "./books";
import { disagreements } from "./closing";
import { type Command, applyCommand } from "./commands";
import { balanceOf } from "./journal";
import { suggestMatch } from "./matching";
import { type Cents, cents } from "./money";

const sample = sampleBooks();
const run = (books: Books, command: Command) => applyCommand(books, command, { actorId: "elena", now: NOW });
const must = (books: Books, command: Command) => {
  const result = run(books, command);
  if (!result.ok) throw new Error(`${result.error.code}: ${result.error.message}`);
  return result.value;
};
const unpaid = sample.bills.filter((bill) => amountDue(bill) > 0 && bill.paid === 0);
const [bill, other] = unpaid;
if (!bill || !other) throw new Error("The sample has too few unpaid bills");
const now = (books: Books, id = bill.id) => findById(books.bills, id) ?? bill;
const pay = (books: Books, amount: number, on: typeof TODAY = TODAY): Command => ({ type: "record_bill_payment", billId: bill.id, revision: now(books).revision, amount: cents(amount), on });
const codeOf = (books: Books, command: Command) => {
  const result = run(books, command);
  return result.ok ? "ok" : result.error.code;
};
const withLine = (books: Books, amount: Cents, description: string): { readonly books: Books; readonly line: BankLine } => {
  const line: BankLine = { id: "x", on: TODAY, amount, description, revision: 1 };
  return { line, books: { ...books, bankBalance: cents(books.bankBalance + amount), bankLines: [...books.bankLines, line] } };
};

describe("a payment to a vendor", () => {
  it("can be in parts, waits for the bank, and can be taken back", () => {
    const part = must(sample, pay(sample, 1_00)).books;
    expect([now(part).paid, billStatus(now(part), TODAY)]).toEqual([1_00, "Partly paid"]);
    const whole = must(part, pay(part, amountDue(now(part)))).books;
    expect(billStatus(now(whole), TODAY)).toBe("Paid");
    expect(balanceOf(whole, "2020") - balanceOf(sample, "2020")).toBe(bill.amount);
    expect(waitingItems(whole)).toHaveLength(waitingItems(sample).length + 2);
    expect(disagreements(whole)).toEqual([]);
    const last = whole.billPayments.at(-1);
    if (!last) throw new Error("No payment");
    const back = must(whole, { type: "reverse_bill_payment", billId: bill.id, revision: now(whole).revision, paymentId: last.id }).books;
    expect(now(back).paid).toBe(1_00);
    expect(findById(back.billPayments, last.id)).toBeUndefined();
    expect(disagreements(back)).toEqual([]);
  });

  it("is refused when it is too much, too early, too late or was seen before", () => {
    expect(codeOf(sample, pay(sample, bill.amount + 1))).toBe("overpaid");
    expect(codeOf(sample, pay(sample, 0))).toBe("invalid_input");
    expect(codeOf(sample, pay(sample, 1, "2026-12-31"))).toBe("invalid_input");
    expect(codeOf(sample, pay(sample, 1, "2026-01-02"))).toBe("invalid_input");
    const paid = must(sample, pay(sample, 1)).books;
    expect(codeOf(paid, pay(sample, 1))).toBe("stale");
  });

  it("keeps its entry from being reversed alone, and its bill from being taken back", () => {
    const { books, outcome } = must(sample, pay(sample, 1));
    if (outcome.kind !== "bill") throw new Error(outcome.kind);
    expect(codeOf(books, { type: "reverse", entryId: outcome.entry.id })).toBe("not_reversible");
    expect(codeOf(books, { type: "reverse", entryId: bill.entryId })).toBe("not_reversible");
  });
});

describe("a bank line that pays bills", () => {
  it("is recognised by the bill's number, pays it and gives it back", () => {
    const { books, line } = withLine(sample, cents(-bill.amount), `ACH ${bill.number}`);
    const suggestion = suggestMatch(books, line);
    expect(suggestion).toMatchObject({ match: { kind: "bills", allocations: [{ billId: bill.id, amount: bill.amount }] }, reason: `Pays bill ${bill.number} in full`, isExact: false });
    if (!suggestion) throw new Error("No suggestion");
    const paid = must(books, { type: "match_bank_line", lineId: "x", revision: 1, match: suggestion.match }).books;
    expect(amountDue(now(paid))).toBe(0);
    expect(balanceOf(paid, "2020")).toBe(balanceOf(sample, "2020"));
    expect(disagreements(paid)).toEqual([]);
    const undone = must(paid, { type: "unmatch_bank_line", lineId: "x", revision: 2 }).books;
    expect(amountDue(now(undone))).toBe(bill.amount);
    expect(undone.balances).toEqual(sample.balances);
  });

  it("can pay several, each once and only with money that went out", () => {
    const both = cents(-(bill.amount + other.amount));
    const { books } = withLine(sample, both, "ONLINE TRANSFER");
    const match = (allocations: readonly { readonly billId: string; readonly amount: Cents }[]): Command => ({ type: "match_bank_line", lineId: "x", revision: 1, match: { kind: "bills", allocations } });
    const whole = [{ billId: bill.id, amount: bill.amount }, { billId: other.id, amount: other.amount }];
    expect(codeOf(books, match(whole))).toBe("ok");
    expect(codeOf(books, match(whole.slice(1)))).toBe("unbalanced");
    expect(codeOf(books, match([...whole, ...whole]))).toBe("invalid_input");
    expect(codeOf(withLine(sample, cents(100), "IN").books, match([{ billId: bill.id, amount: cents(100) }]))).toBe("invalid_input");
  });
});
