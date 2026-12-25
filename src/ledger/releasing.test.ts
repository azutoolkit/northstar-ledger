import { describe, expect, it } from "vitest";
import { NOW, TODAY } from "@/data/clock";
import { payableBills, paymentBooks } from "@/data/payment-books";
import { sampleBooks } from "@/data/seed";
import { type Books, amountDue, findById, mayApprove } from "./books";
import { type BillPayment, moneyAtPlaid, oppositeOf, waitingItems } from "./bank";
import { addDays } from "./calendar";
import { disagreements } from "./closing";
import { type Command, applyCommand } from "./commands";
import { balanceOf } from "./journal";
import { suggestMatch } from "./matching";
import { type Cents, add, cents } from "./money";
import { agreedBy, isLeavingNow, missingAtPlaid, needsSecond, totalOf } from "./payment-runs";
import { workingSet } from "./working-set";

const HOUR = 3_600_000;
const later = (hours: number): string => new Date(Date.parse(NOW) + hours * HOUR).toISOString();

const run = (books: Books, command: Command, actorId = "elena", now: string = NOW) => applyCommand(books, command, { actorId, now });
const must = (books: Books, command: Command, actorId?: string, now?: string): Books => {
  const result = run(books, command, actorId, now);
  if (!result.ok) throw new Error(`${result.error.code}: ${result.error.message}`);
  return result.value.books;
};
const refusal = (books: Books, command: Command, actorId?: string) => {
  const result = run(books, command, actorId);
  return result.ok ? "nothing" : result.error.message;
};

const LIMIT = cents(500_00);
const sample = must(sampleBooks(), { type: "change_policy", changes: { dualApprovalAbove: LIMIT } });
const [first, second] = payableBills(sample).filter((bill) => amountDue(bill) >= 400_00);
if (!first || !second) throw new Error("The sample has too few bills to pay");

const prepare = (runId: string, billId: string, amount: Cents): Command => ({ type: "prepare_payments", runId, way: "FILE", payments: [{ billId, revision: findById(sample.bills, billId)?.revision ?? 0, amount }] });
const release = (runId: string, revision = 1): Command => ({ type: "release_payments", runId, revision });
const statusOf = (books: Books, id: string) => findById(books.paymentRuns, id)?.status;

describe("releasing a payment", () => {
  it("takes one person up to the limit, and a second above it", () => {
    const small = must(must(sample, prepare("a", first.id, LIMIT)), release("a"));
    expect(statusOf(small, "a")).toBe("RELEASED");
    const large = must(must(sample, prepare("a", first.id, cents(LIMIT + 1))), release("a"));
    expect(statusOf(large, "a")).toBe("PREPARED");
    expect(refusal(large, release("a", 2))).toBe("You already released this. It needs a second person.");
    expect(statusOf(must(large, release("a", 2), "tom"), "a")).toBe("RELEASED");
  });

  it("counts together what one person released alone within a day, even when it was called off", () => {
    let books = must(must(sample, prepare("a", first.id, cents(300_00))), release("a"));
    books = must(must(books, { type: "cancel_payments", runId: "a", revision: 2 }), prepare("b", second.id, cents(300_00)));
    const waiting = findById(books.paymentRuns, "b");
    if (!waiting) throw new Error("It was not prepared");
    expect(needsSecond(books, waiting, "elena", NOW)).toBe(true);
    expect(needsSecond(books, waiting, "tom", NOW)).toBe(false);
    expect(needsSecond(books, waiting, "elena", later(23))).toBe(true);
    expect(needsSecond(books, waiting, "elena", later(24))).toBe(false);
  });

  it("is enough from the only person who may", () => {
    const alone: Books = { ...sample, people: sample.people.map((person) => (person.id === "elena" ? person : { ...person, access: "VIEWER" })) };
    expect(statusOf(must(must(alone, prepare("a", first.id, cents(LIMIT + 1))), release("a")), "a")).toBe("RELEASED");
  });

  it("stops when the vendor is paid somewhere else by now", () => {
    const books = must(sample, prepare("a", first.id, cents(1_00)));
    const moved: Books = { ...books, vendorAccounts: books.vendorAccounts.map((account) => (account.vendorId === first.vendorId ? { ...account, id: "another" } : account)) };
    expect(refusal(moved, release("a"))).toMatch(/^The bank details of .* changed since\./);
  });
});

describe("a bill in a payment", () => {
  const books = must(sample, prepare("a", first.id, cents(1_00)));

  it("is not paid twice, or taken back", () => {
    const told = "This bill is in payment 1, which was not sent yet. Cancel that first.";
    expect(refusal(books, prepare("b", first.id, cents(1_00)))).toBe(told);
    expect(refusal(books, { type: "record_bill_payment", billId: first.id, revision: first.revision, amount: cents(1_00), on: TODAY })).toBe(told);
    if (first.entryId) expect(refusal(books, { type: "reverse", entryId: first.entryId })).toBe(told);
    const free = must(books, { type: "cancel_payments", runId: "a", revision: 1 });
    expect(refusal(free, prepare("b", first.id, cents(1_00)))).toBe("nothing");
  });

  it("is paid once the file is at the bank", () => {
    const sent = must(must(books, release("a")), { type: "confirm_file", runId: "a", revision: 2, on: TODAY });
    expect(findById(sent.bills, first.id)?.paid).toBe(first.paid + 1_00);
    expect(balanceOf(sent, "2020") - balanceOf(sample, "2020")).toBe(1_00);
    expect(disagreements(sent)).toEqual([]);
  });
});

describe("a payment that came back", () => {
  // Its bill is in another payment that waits, too.
  const books = must(paymentBooks(), { type: "cancel_payments", runId: "run-agreed", revision: 2 });
  const back = findById(books.bankLines, "bank-back");
  if (!back) throw new Error("The sample has no return");

  it("is found by its amount and name, and never matched without a person", () => {
    const suggested = suggestMatch(books, back);
    expect(suggested).toMatchObject({ match: { kind: "returned" }, isExact: false });
  });

  it("is owed again, and the undo is refused once it was paid again", () => {
    const match = suggestMatch(books, back)?.match;
    if (match?.kind !== "returned") throw new Error("The return was not found");
    const payment = findById(books.billPayments, match.paymentId);
    const before = findById(books.bills, payment?.billId ?? "");
    const returned = must(books, { type: "match_bank_line", lineId: back.id, revision: 1, match });
    const bill = findById(returned.bills, before?.id ?? "");
    if (!bill || !before) throw new Error("The bill is missing");
    expect(bill.paid).toBe(before.paid - 101_00);
    expect(findById(returned.paymentRuns, "run-earlier")?.items.map(({ status }) => status)).toEqual(["RETURNED", "PAID"]);
    expect(disagreements(returned)).toEqual([]);
    const undo: Command = { type: "unmatch_bank_line", lineId: back.id, revision: 2 };
    expect(findById(must(returned, undo).bills, bill.id)?.paid).toBe(before.paid);
    const again = must(returned, { type: "record_bill_payment", billId: bill.id, revision: bill.revision, amount: amountDue(bill), on: TODAY });
    expect(refusal(again, undo)).toMatch(/was paid again or taken back since, so this payment stays returned\.$/);
  });

  it("matches a file that the bank shows as one line", () => {
    const line = findById(books.bankLines, "bank-several");
    const paid = findById(books.paymentRuns, "run-several");
    if (!line || !paid) throw new Error("The sample has no such file");
    expect(-line.amount).toBe(totalOf(paid));
    expect(suggestMatch(books, line)).toMatchObject({ match: { kind: "clearing", itemIds: paid.items.map(({ paymentId }) => paymentId) }, isExact: true });
  });

  it("leaves a doubt about money of the same amount before anybody matched what took it", () => {
    const sent = findById(books.paymentRuns, "run-earlier")?.items[0]?.paymentId;
    const customer = books.invoices.find(({ state, payments }) => state === "ISSUED" && payments.length === 0);
    const line = { ...back, description: "DEPOSIT" };
    if (!sent || !customer) throw new Error("The sample has no such payment or invoice");
    const paid = must(books, { type: "record_payment", invoiceId: customer.id, revision: customer.revision, amount: back.amount, on: TODAY });
    const unmatched = (payment: BillPayment): BillPayment => {
      const { bankLineId, ...open } = payment;
      expect(bankLineId).toBeDefined();
      return open;
    };
    const waiting = { ...paid, billPayments: paid.billPayments.map((one) => (one.id === sent ? unmatched(one) : one)) };
    expect(suggestMatch(waiting, line)?.isExact).toBe(false);
    expect(suggestMatch({ ...paid, billPayments: paid.billPayments.filter(({ id }) => id !== sent) }, line)?.isExact).toBe(true);
  });

  it("is no return when somebody takes back what never left", () => {
    const sent = books.paymentRuns.find(({ way, status, items }) => way === "FILE" && status === "SENT" && items.some(({ paymentId }) => books.billPayments.some(({ id, bankLineId }) => id === paymentId && !bankLineId)));
    const item = sent?.items.find(({ paymentId }) => books.billPayments.some(({ id, bankLineId }) => id === paymentId && !bankLineId));
    const bill = findById(books.bills, item?.billId ?? "");
    if (!sent || !item?.paymentId || !bill) throw new Error("The sample has no payment on its way");
    const after = must(books, { type: "reverse_bill_payment", billId: bill.id, revision: bill.revision, paymentId: item.paymentId });
    expect(findById(after.paymentRuns, sent.id)?.items.find(({ billId }) => billId === bill.id)?.status).toBe("DROPPED");
    expect(disagreements(after)).toEqual([]);
  });

  it("stays at hand for 90 days, and longer while it is open", () => {
    const after = new Date(Date.parse(`${addDays(TODAY, 91)}T12:00:00Z`)).toISOString();
    expect(workingSet(paymentBooks(), after).paymentRuns.map(({ id }) => id)).toEqual(["run-half", "run-released", "run-waiting", "run-agreed"]);
  });
});

describe("a payment through Plaid", () => {
  const books = paymentBooks();

  it("takes money that lies there, and nothing the bank would show", () => {
    // 300.00 and 55.01 went there, 20.00 came back, and 30.00 and 12.00 were paid from it. What was returned is there again.
    expect(moneyAtPlaid(books)).toBe(293_01);
    expect(disagreements(books)).toEqual([]);
    const paid = new Set(books.billPayments.filter(({ via }) => via === "PLAID").map(({ id }) => id));
    expect(paid.size).toBe(3);
    expect(waitingItems(books).filter(({ id }) => paid.has(id))).toEqual([]);
  });

  it("is only called off where it did not leave", () => {
    const after = must(books, { type: "cancel_payments", runId: "run-half", revision: 3 });
    expect(findById(after.paymentRuns, "run-half")).toMatchObject({ status: "SENT", items: [{ status: "PAID" }, { status: "DROPPED" }] });
  });

  it("finds the money that moved there by Plaid's number, also when something else has the same amount", () => {
    const line = findById(books.bankLines, "bank-5e6f7a8b-to-plaid");
    if (!line) throw new Error("The sample has no such line");
    const match = { kind: "clearing", itemIds: ["5e6f7a8b-to-plaid"], acceptFee: false };
    expect(suggestMatch(books, line)).toEqual({ match, isExact: true, reason: "Plaid's number is on this line" });
    const other = { ...line, description: "ACH DEBIT" };
    expect(suggestMatch({ ...books, bankLines: books.bankLines.map((one) => (one === line ? other : one)) }, other)).toBeNull();
  });
});

describe("money for payments through Plaid", () => {
  const [half] = paymentBooks().paymentRuns.filter(({ id }) => id === "run-half");
  if (!half) throw new Error("The payment is missing");
  const open = totalOf({ items: half.items.filter(({ status }) => status === "OPEN") });
  const holding = (available: number, arriving = 0): Books => ({
    ...paymentBooks(), paymentRuns: [half], plaid: { available: cents(available), arriving: cents(arriving), checkedAt: NOW },
  });

  it("is what others do not need, and what comes counts already", () => {
    const enough = open + 100_00;
    expect(missingAtPlaid(holding(enough), cents(100_00))).toBe(0);
    expect(missingAtPlaid(holding(enough - 1), cents(100_00))).toBe(1);
    expect(missingAtPlaid(holding(0, enough - 1), cents(100_00))).toBe(1);
    // What others still miss is theirs to bring.
    expect(missingAtPlaid(holding(0), cents(100_00))).toBe(100_00);
    expect(missingAtPlaid({ ...paymentBooks(), paymentRuns: [half] }, cents(100_00))).toBeNull();
  });

  it("leaves now when there is enough of it, and nothing is wrong", () => {
    expect([holding(open), holding(open - 1), holding(0, open)].map(isLeavingNow)).toEqual([true, false, false]);
    expect(isLeavingNow({ ...holding(open), paymentRuns: [{ ...half, trouble: "Refused" }] })).toBe(false);
  });
});

describe("two lines of opposite amounts", () => {
  const start = paymentBooks();
  const first = start.bankLines.find(({ match, takesBack }) => !match && !takesBack);
  if (!first) throw new Error("The sample has no open line");
  const opposite = { id: "opposite", on: TODAY, description: "ACH RETURN", amount: cents(-first.amount), revision: 1 };
  const books = { ...start, bankLines: [...start.bankLines, opposite], bankBalance: add(start.bankBalance, opposite.amount) };
  const cancel: Command = { type: "match_bank_line", lineId: "opposite", revision: 1, match: { kind: "cancel", lineId: first.id } };

  it("cancel each other out when a person says so, and open again together", () => {
    expect(oppositeOf(books, opposite)?.amount).toBe(first.amount);
    const after = must(books, cancel);
    expect(after.journal).toHaveLength(books.journal.length);
    expect(disagreements(after)).toEqual([]);
    const open = must(after, { type: "unmatch_bank_line", lineId: first.id, revision: first.revision + 1 });
    expect(open.bankLines.filter(({ id, match }) => [first.id, "opposite"].includes(id) && match)).toEqual([]);
  });

  it("need an owner above the limit, because that puts money aside without a document", () => {
    const strict = { ...books, policy: { ...books.policy, dualApprovalAbove: cents(0) } };
    const clerk = strict.people.find((person) => mayApprove(person) && person.access !== "OWNER");
    const refused = applyCommand(strict, cancel, { actorId: clerk?.id ?? "", now: NOW });
    expect(refused).toMatchObject({ ok: false, error: { code: "not_allowed" } });
  });

  it("do not when the amounts differ", () => {
    const other = { ...opposite, amount: cents(opposite.amount + 1) };
    expect(refusal({ ...books, bankLines: books.bankLines.map((one) => (one === opposite ? other : one)) }, cancel)).toMatch(/^Only a line/);
  });
});

describe("a yes that counts no more", () => {
  it("is that of somebody who may only look since, or was removed", () => {
    const books = paymentBooks();
    const run = findById(books.paymentRuns, "run-agreed");
    if (!run?.releases[0]) throw new Error("The sample has no payment that one person agreed to");
    const by = run.releases[0].by;
    expect(agreedBy(books, run)).toBe(1);
    expect(agreedBy({ ...books, people: books.people.filter(({ id }) => id !== by) }, run)).toBe(0);
    expect(agreedBy({ ...books, people: books.people.map((one) => (one.id === by ? { ...one, access: "VIEWER" as const } : one)) }, run)).toBe(0);
  });
});
