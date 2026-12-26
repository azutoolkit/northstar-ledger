import { describe, expect, it } from "vitest";
import { NOW, TODAY } from "@/data/clock";
import { paymentBooks } from "@/data/payment-books";
import { sampleBooks } from "@/data/seed";
import { serviceBooks } from "@/data/service-books";
import { takenBackBooks } from "@/data/taken-back-books";
import type { SalesDocument } from "@/data/use-sales-documents";
import { concernsOf } from "@/features/overview/attention";
import { scaleFor } from "@/features/overview/scale";
import { activityOf, resultOf, revenueOf, spendingOf } from "@/ledger/activity";
import { cashBalance, netOf, waitingItems } from "@/ledger/bank";
import { type Books, amountDue, customerName } from "@/ledger/books";
import { monthStart } from "@/ledger/calendar";
import { cashAhead } from "@/ledger/forecast";
import { invoiceDue } from "@/ledger/invoices";
import { balanceOf, credit, debit } from "@/ledger/journal";
import { ZERO, cents, sumBy } from "@/ledger/money";
import { workingSet } from "@/ledger/working-set";

const books = sampleBooks();

describe("the months", () => {
  it("cross the turn of a year", () => {
    expect(monthStart("2026-02-28", 2)).toBe("2025-12-01");
    expect(monthStart("2026-12-24")).toBe("2026-12-01");
  });

  it("come to the balances of the accounts, since the company is younger than six months", () => {
    const months = activityOf(books.journal, TODAY);
    expect(months).toHaveLength(6);
    expect(sumBy(months, revenueOf)).toBe(balanceOf(books, "4010") - balanceOf(books, "4020"));
    expect(months.every((month) => resultOf(month) === revenueOf(month) - spendingOf(month))).toBe(true);
  });

  it("leave out what is no revenue or expense, and what is older or later", () => {
    const template = books.journal.find(({ source }) => source.type === "BILL");
    if (!template) throw new Error("The sample has no entries");
    const lines = [debit("5020", cents(500)), credit("1010", cents(500))];
    const months = activityOf([{ ...template, lines, postingDate: "2026-06-30" }, { ...template, lines, postingDate: "2027-01-01" }, { ...template, lines, postingDate: "2026-12-31" }], TODAY);
    expect(months.map(({ net }) => net)).toEqual([{}, {}, {}, {}, {}, { "5020": 500 }]);
  });
});

describe("cash ahead", () => {
  const ahead = cashAhead(books, TODAY);

  it("ends with everything due by then, and leaves out late invoices", () => {
    const { on } = ahead.last;
    const way = sumBy(waitingItems(books), (item) => cents(item.side === "in" ? netOf(item) : -netOf(item)));
    const coming = sumBy(books.invoices.filter(({ dueDate }) => dueDate >= TODAY && dueDate <= on), invoiceDue);
    const going = sumBy(books.bills.filter(({ dueDate }) => dueDate <= on), amountDue);
    expect(on).toBe("2027-01-23");
    expect(ahead.last.balance).toBe(cashBalance(books) + way + coming - going);
    expect(ahead.late).toBe(sumBy(books.invoices.filter(({ dueDate }) => dueDate < TODAY), invoiceDue));
    expect(ahead.late).toBeGreaterThan(0);
  });

  it("takes a late bill as paid today", () => {
    const [bill] = books.bills.filter((one) => amountDue(one) > 0);
    if (!bill) throw new Error("The sample has no open bill");
    const late: Books = { ...books, bills: [{ ...bill, dueDate: "2026-11-01" }] };
    expect(cashAhead(late, TODAY).days[0]?.movements).toContainEqual(expect.objectContaining({ id: bill.id, amount: -amountDue(bill) }));
  });

  it("is the same from the part of the books that is loaded", () => {
    expect(cashAhead(workingSet(books, NOW), TODAY)).toEqual(ahead);
  });
});

describe("what needs attention", () => {
  const concerns = (of: Books) => concernsOf(of, cashAhead(of, TODAY), "elena", TODAY);

  it("begins with what is wrong", () => {
    const broke: Books = { ...books, balances: { ...books.balances, "1010": cents(100), "2010": ZERO } };
    expect(concerns(broke).slice(0, 2).map(({ title }) => title)).toEqual(["The ledger and the documents disagree", expect.stringMatching(/^Cash could run out on /)]);
    expect(concerns(books)[0]?.title).toMatch(/stopped$/);
  });

  it("names what only a person can explain about money at a service", () => {
    const found = concerns(serviceBooks()).filter(({ title }) => title.endsWith("an explanation"));
    expect(found.map(({ title, href }) => [title, href])).toEqual([
      ["1 disputed payment needs an explanation", "/bank?movement=mv-dispute"],
      ["5 refunds need an explanation", "/bank"],
      ["3 payments came without an open invoice and need an explanation", "/bank"],
      ["2 other amounts at a payment service need an explanation", "/bank"],
    ]);
    expect(found.at(-1)?.names).toEqual(["Square"]);
  });

  it("says when the bank took back what was matched already", () => {
    const taken = takenBackBooks();
    const lines = taken.bankLines.filter(({ takesBack }) => takesBack && books.bankLines.some(({ id, match }) => id === takesBack && match));
    const found = (of: Books) => concerns(of).filter(({ title }) => title.startsWith("The bank took back"));
    expect(found(taken)).toMatchObject([{ title: `The bank took back ${lines.length} lines that were matched`, href: "/bank", isStop: true }]);
    const [one] = lines;
    const only = { ...taken, bankLines: taken.bankLines.filter(({ id, takesBack }) => !takesBack || id === one?.id) };
    expect(found(only)).toMatchObject([{ title: expect.stringMatching(/^The bank took back [\d,.]+$/), href: `/bank?line=${one?.id}` }]);
    expect(found(workingSet(only, NOW))).toHaveLength(1);
  });

  it("tells of payments until their bills are paid another way", () => {
    const paying = paymentBooks();
    const found = (of: Books) => concerns(of).filter(({ href }) => href.startsWith("/payments")).map(({ title, isStop = false }) => [title, isStop]);
    // Those bills are in another payment again.
    expect(found(paying)).toEqual([["1 payment waits to be released", false]]);
    const failed = { ...paying, paymentRuns: paying.paymentRuns.filter(({ id }) => id === "run-came-back") };
    expect(found(failed)).toEqual([["1 payment came back", true], ["1 payment was refused", true]]);
    const settled = { ...failed, bills: paying.bills.map((bill) => ({ ...bill, paid: bill.amount })) };
    expect(found(settled)).toEqual([]);
    const [released] = paying.paymentRuns.filter(({ way, status }) => way === "FILE" && status === "RELEASED");
    if (!released?.payOn) throw new Error("No file is waiting");
    expect(found({ ...paying, paymentRuns: [{ ...released, payOn: TODAY }] })).toEqual([["1 bank file was not confirmed", false]]);
    const plaid = { available: cents(5_00), arriving: ZERO, checkedAt: NOW, difference: cents(-5_00) };
    expect(found({ ...paying, plaid, paymentRuns: [{ ...released, way: "PLAID", trouble: "Refused" }] })).toEqual([["1 payment does not go out", true], ["Plaid and these books disagree", true]]);
  });

  it("names contracts nobody has looked at, and those nobody could read", () => {
    const file = (id: string, status: SalesDocument["status"], billed: SalesDocument["billed"] = []): SalesDocument => ({ id, name: `${id}.pdf`, status, listed: 3, addedBy: "elena", addedAt: NOW, billed });
    const found = (...files: readonly SalesDocument[]) =>
      concernsOf(books, cashAhead(books, TODAY), "elena", TODAY, files).filter(({ href }) => href.startsWith("/invoices")).filter(({ title }) => !title.includes("late")).map(({ title, names, href }) => [title, names, href]);
    expect(found(file("a", "READY"), file("b", "FAILED"), file("c", "RECEIVED"), file("d", "READY", [{ payment: 0, invoiceId: "inv-1" }]))).toEqual([
      ["1 file is ready to be billed", ["a.pdf"], "/invoices?contract=a"],
      ["1 contract could not be read", ["b.pdf"], "/invoices"],
    ]);
    expect(found(file("a", "READY"), file("b", "READY"))).toEqual([["2 files are ready to be billed", ["a.pdf", "b.pdf"], "/invoices"]]);
    expect(found(file("c", "RECEIVED"))).toEqual([]);
  });

  it("says which repeating invoices were left as drafts, until somebody acts on them", () => {
    const [draft] = books.invoices.filter(({ state }) => state === "DRAFT");
    if (!draft) throw new Error("The sample has no draft");
    const found = (...invoices: Books["invoices"]) => concerns({ ...books, invoices }).filter(({ title }) => title.includes("repeating"));
    const left = { ...draft, repeatingId: "r1", repeatedOn: TODAY, note: "This was not sent by itself. This customer has no email address." };
    expect(found(left)).toEqual([{ title: "1 repeating invoice was left as a draft", names: [customerName(books, draft.customerId), left.note], href: `/invoices?invoice=${draft.id}` }]);
    expect(found(left, { ...left, id: "another" })).toMatchObject([{ title: "2 repeating invoices were left as drafts", href: "/invoices" }]);
    const [plain] = books.invoices.filter(({ note }) => note === undefined);
    if (!plain) throw new Error("Every invoice of the sample has a note");
    const meant = { ...plain, state: "DRAFT", repeatingId: "r1", repeatedOn: TODAY } as const;
    expect(found(meant, { ...left, state: "ISSUED" })).toEqual([]);
  });

  it("is nothing when nothing waits", () => {
    expect(concerns({ ...books, proposals: [], invoices: [], bills: [], vendorCredits: [], bankLines: [], cardBatches: [], billPayments: [], vendorAccounts: [], balances: {} })).toEqual([]);
  });
});

describe("a scale", () => {
  it("holds zero and every amount, on round steps", () => {
    for (const amounts of [[0], [1], [4_825_000, 2_000_000], [-31_050, 900_000], [-5, -900], [9_999_999_999]]) {
      const { ticks, heightOf } = scaleFor(amounts.map(cents));
      expect(ticks).toContain(0);
      expect(ticks.length).toBeLessThanOrEqual(6);
      for (const amount of amounts) {
        expect(heightOf(cents(amount))).toBeGreaterThanOrEqual(0);
        expect(heightOf(cents(amount))).toBeLessThanOrEqual(100);
      }
    }
  });
});
