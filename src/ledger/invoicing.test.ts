import * as fc from "fast-check";
import { describe, expect, it } from "vitest";
import { NOW, TODAY } from "@/data/clock";
import { sampleBooks } from "@/data/seed";
import { type Books, findById } from "./books";
import { type Command, applyCommand } from "./commands";
import { type Invoice, type InvoiceTerms, amountCredited, amountPaid, invoiceDue, invoiceStatus, invoiceTotal, salesTax } from "./invoices";
import type { InvoiceCommand } from "./invoicing";
import { balanceOf, checkLines, findReversal } from "./journal";
import { cents, share, sumBy } from "./money";

const sample = sampleBooks();
const run = (books: Books, command: Command) => applyCommand(books, command, { actorId: "elena", now: NOW });
const must = (books: Books, command: Command): Books => {
  const result = run(books, command);
  if (!result.ok) throw new Error(`${result.error.code}: ${result.error.message}`);
  return result.value.books;
};
const codeOf = (books: Books, command: Command) => {
  const result = run(books, command);
  return result.ok ? "ok" : result.error.code;
};
const get = (books: Books, id: string): Invoice => {
  const invoice = findById(books.invoices, id);
  if (!invoice) throw new Error(id);
  return invoice;
};
const on = (books: Books, invoiceId: string) => ({ invoiceId, revision: get(books, invoiceId).revision });

const terms: InvoiceTerms = {
  customerId: "juniper", issueDate: TODAY, dueDate: "2027-01-23", taxBps: 800, items: [{ description: " Beans ", quantity: 3, unitPrice: cents(3333) }],
};
const issue: InvoiceCommand = { type: "finalize_invoice", invoiceId: "x", revision: 0, terms };
const issuedBooks = must(sample, issue);
const linesOf = (books: Books) => books.journal.at(-1)?.lines.map((line) => [line.account, line.debit, line.credit]);
const OVERDUE = "inv-bluebird-2026-11-20";

function expectSound(books: Books) {
  for (const entry of books.journal) expect(checkLines(entry.lines).ok).toBe(true);
  expect(balanceOf(books.journal, "1020")).toBe(sumBy(books.invoices, invoiceDue));
  for (const invoice of books.invoices) {
    if (invoice.state === "ISSUED") expect(invoiceDue(invoice)).toBeGreaterThanOrEqual(0);
  }
  const waiting = books.invoices.flatMap((invoice) => invoice.payments).filter((payment) => !payment.settled);
  expect(balanceOf(books.journal, "1030")).toBe(sumBy(waiting, (payment) => payment.amount));
}

describe("the sample invoices", () => {
  it("equal accounts receivable", () => expectSound(sample));
  it("show every state a new user should meet", () => {
    const states = new Set(sample.invoices.map((invoice) => invoiceStatus(invoice, TODAY)));
    expect(states).toEqual(new Set(["Paid", "Overdue", "Open", "Partly paid", "Draft"]));
  });
});

describe("a draft", () => {
  it("is saved without touching the ledger, and takes no number", () => {
    const books = must(sample, { ...issue, type: "save_invoice" });
    expect(books.journal).toBe(sample.journal);
    expect(get(books, "x")).toMatchObject({ state: "DRAFT", number: null, items: [{ description: "Beans" }] });
  });

  it.each<[string, Partial<InvoiceTerms>]>([
    ["an unknown customer", { customerId: "nobody" }],
    ["no items", { items: [] }],
    ["a blank description", { items: [{ description: " ", quantity: 1, unitPrice: cents(1) }] }],
    ["half a unit", { items: [{ description: "a", quantity: 0.5, unitPrice: cents(2) }] }],
    ["a free item", { items: [{ description: "a", quantity: 1, unitPrice: cents(0) }] }],
    ["a due date before the invoice date", { dueDate: "2026-12-01" }],
    ["a made-up tax rate", { taxBps: 5 }],
    ["a future date", { issueDate: "2026-12-30" }],
  ])("cannot be finalized with %s", (_, wrong) => {
    expect(codeOf(sample, { ...issue, terms: { ...terms, ...wrong } })).toBe("invalid_input");
  });

  it("cannot be finalized into a closed period", () => {
    expect(codeOf(sample, { ...issue, terms: { ...terms, issueDate: "2026-11-30" } })).toBe("period_closed");
  });
});

describe("a finalized invoice", () => {
  it("posts receivable against revenue and tax, with the next number", () => {
    // 3 x 33.33 = 99.99, and 8% of it is 7.9992.
    expect(linesOf(issuedBooks)).toEqual([["1020", 10799, 0], ["4010", 0, 9999], ["2100", 0, 800]]);
    expect(get(issuedBooks, "x").number).toBe(Math.max(...sample.invoices.map((invoice) => invoice.number ?? 0)) + 1);
    expectSound(issuedBooks);
  });

  it("cannot be edited or finalized again", () => {
    const again = { ...on(issuedBooks, "x"), terms };
    expect(codeOf(issuedBooks, { type: "save_invoice", ...again })).toBe("wrong_state");
    expect(codeOf(issuedBooks, { type: "finalize_invoice", ...again })).toBe("wrong_state");
    expect(codeOf(issuedBooks, issue)).toBe("stale");
  });

  it("is paid through clearing, never beyond what is owed", () => {
    const pay = (books: Books, amount: number): Command => ({ type: "record_payment", ...on(books, "x"), amount: cents(amount), on: TODAY });
    expect(codeOf(issuedBooks, pay(issuedBooks, 10800))).toBe("overpaid");
    expect(codeOf(issuedBooks, pay(issuedBooks, 0))).toBe("invalid_input");
    const part = must(issuedBooks, pay(issuedBooks, 799));
    expect(linesOf(part)).toEqual([["1030", 799, 0], ["1020", 0, 799]]);
    expect(invoiceStatus(get(part, "x"), TODAY)).toBe("Partly paid");
    const full = must(part, pay(part, 10000));
    expect(invoiceStatus(get(full, "x"), TODAY)).toBe("Paid");
    expectSound(full);
  });

  it("takes back a payment, unless the bank already has it", () => {
    const paid = must(issuedBooks, { type: "record_payment", ...on(issuedBooks, "x"), amount: cents(500), on: TODAY });
    const paymentId = get(paid, "x").payments[0]?.id ?? "";
    const back = must(paid, { type: "reverse_payment", ...on(paid, "x"), paymentId });
    expect(invoiceDue(get(back, "x"))).toBe(10799);
    expectSound(back);
    const deposited = get(sample, "inv-oakline-2026-12-15");
    expect(codeOf(sample, { type: "reverse_payment", ...on(sample, deposited.id), paymentId: deposited.payments[0]?.id ?? "" })).toBe("not_reversible");
  });

  it("is voided by a reversing entry, only while nothing was paid or credited", () => {
    const voided = must(issuedBooks, { type: "void_invoice", ...on(issuedBooks, "x") });
    expect(findReversal(voided.journal, get(voided, "x").entryId ?? "")).toBeDefined();
    expectSound(voided);
    expect(codeOf(voided, { type: "void_invoice", ...on(voided, "x") })).toBe("wrong_state");
    const partly = "inv-oakline-2026-12-15";
    expect(codeOf(sample, { type: "void_invoice", ...on(sample, partly) })).toBe("wrong_state");
  });

  it("is written off against the allowance, only when overdue", () => {
    expect(codeOf(issuedBooks, { type: "write_off_invoice", ...on(issuedBooks, "x") })).toBe("wrong_state");
    const due = invoiceDue(get(sample, OVERDUE));
    const books = must(sample, { type: "write_off_invoice", ...on(sample, OVERDUE) });
    expect(linesOf(books)).toEqual([["1025", due, 0], ["1020", 0, due]]);
    expectSound(books);
  });

  it("returns exactly the tax charged, however many notes the credit is split into", () => {
    fc.assert(
      fc.property(fc.array(fc.integer({ min: 1, max: 4000 }), { maxLength: 8 }), (amounts) => {
        const taxBefore = balanceOf(sample.journal, "2100");
        const credit = (books: Books, amount: number) =>
          must(books, { type: "credit_invoice", ...on(books, "x"), amount: cents(amount), reason: "Damaged" });
        let books = issuedBooks;
        for (const amount of amounts) if (amount <= invoiceDue(get(books, "x"))) books = credit(books, amount);
        const rest = invoiceDue(get(books, "x"));
        if (rest > 0) books = credit(books, rest);
        expect(balanceOf(books.journal, "2100")).toBe(taxBefore);
        expect(invoiceStatus(get(books, "x"), TODAY)).toBe("Credited");
        expectSound(books);
      }),
    );
  });
});

describe("shares", () => {
  it("round half up without losing digits", () => {
    expect(share(cents(5), 1, 2)).toBe(3);
    expect(share(cents(9_007_199_254_740_991), 10_000, 10_000)).toBe(9_007_199_254_740_991);
  });
});

describe("any sequence of invoice commands", () => {
  const ids = ["x", "y", ...sample.invoices.map((invoice) => invoice.id)];
  const step = fc.record({
    type: fc.constantFrom<InvoiceCommand["type"]>(
      "save_invoice", "finalize_invoice", "record_payment", "reverse_payment", "credit_invoice", "void_invoice", "write_off_invoice",
    ),
    id: fc.constantFrom(...ids),
    amount: fc.integer({ min: -10, max: 900_000 }),
    price: fc.integer({ min: 1, max: 900_000 }),
    quantity: fc.integer({ min: 1, max: 9 }),
    taxed: fc.boolean(),
  });

  it("keeps receivables equal to open invoices, and never touches history or a number", () => {
    fc.assert(
      fc.property(fc.array(step, { maxLength: 25 }), (steps) => {
        let books = sample;
        for (const { type, id, amount, price, quantity, taxed } of steps) {
          const invoice = findById(books.invoices, id);
          const command = {
            type, invoiceId: id, revision: invoice?.revision ?? 0, amount: cents(amount), on: TODAY, reason: "No", paymentId: invoice?.payments[0]?.id ?? "",
            terms: { ...terms, taxBps: taxed ? 800 : 0, items: [{ description: "a", quantity, unitPrice: cents(price) }] },
          } satisfies InvoiceCommand & Record<string, unknown>;
          const result = run(books, command);
          if (!result.ok) continue;
          const next = result.value.books;
          expect(next.journal.slice(0, books.journal.length)).toEqual(books.journal);
          const numbers = next.invoices.flatMap(({ number }) => (number === null ? [] : [number])).toSorted((a, b) => a - b);
          expect(numbers).toEqual(numbers.map((_, index) => (numbers[0] ?? 0) + index));
          books = next;
        }
        for (const invoice of books.invoices) {
          expect(amountPaid(invoice) + amountCredited(invoice)).toBeLessThanOrEqual(invoiceTotal(invoice));
          expect(salesTax(invoice)).toBeGreaterThanOrEqual(0);
        }
        expectSound(books);
      }),
      { numRuns: 200 },
    );
  });
});
