import { describe, expect, it } from "vitest";
import { NOW, TODAY } from "@/data/clock";
import { sampleBooks } from "@/data/seed";
import { agingOf } from "./aging";
import type { Books } from "./books";
import { type IsoDate, addDays } from "./calendar";
import { type Command, applyCommand } from "./commands";
import { lateness, lineLabel, runningBalances, spanProblem, statementCsv, statementOf } from "./customer-statement";
import { cents, sumBy } from "./money";

function done(books: Books, command: Command, on: IsoDate = TODAY): Books {
  const result = applyCommand(books, command, { actorId: "elena", now: `${on}${NOW.slice(10)}` });
  if (!result.ok) throw new Error(result.error.message);
  return result.value.books;
}

const ON = { invoiceId: "i1" } as const;
/** A customer of its own, whose account can be counted by hand: 1,000.00 billed on the 2nd, 300.00 paid on the 5th. */
function account(): Books {
  const customer = { type: "add_customer", customer: { id: "quay", name: "Quay Cafe", termsDays: 14 } } as const;
  const billed = done(done(sampleBooks(), customer, "2026-12-02"), {
    type: "finalize_invoice", ...ON, revision: 0,
    terms: { customerId: "quay", issueDate: "2026-12-02", dueDate: "2026-12-16", taxBps: 0, items: [{ description: "Beans", quantity: 10, unitPrice: cents(100_00) }] },
  }, "2026-12-02");
  return done(billed, { type: "record_payment", ...ON, revision: 1, amount: cents(300_00), on: "2026-12-05" }, "2026-12-05");
}
const of = (books: Books, from: IsoDate, to: IsoDate) => statementOf(books, "quay", from, to, TODAY);
const told = (books: Books, from: IsoDate, to: IsoDate) => of(books, from, to).lines.map((line) => [line.on, lineLabel(line), line.amount]);

describe("a customer's statement", () => {
  it("is what a person counts", () => {
    const books = done(account(), { type: "credit_invoice", ...ON, revision: 2, amount: cents(50_00), reason: "Torn bag" }, "2026-12-20");
    const statement = of(books, "2026-12-01", "2026-12-31");
    expect(told(books, "2026-12-01", "2026-12-31")).toEqual([
      ["2026-12-02", "Invoice 1015", 1_000_00], ["2026-12-05", "Payment, invoice 1015", -300_00], ["2026-12-20", "Credit, invoice 1015", -50_00],
    ].map(([on, label, amount]) => [on, String(label).replace("1015", statement.documents[0]?.number ?? ""), amount]));
    expect(statement).toMatchObject({ to: TODAY, before: 0, after: 650_00, deposits: 0 });
    expect(runningBalances(statement)).toEqual([1_000_00, 700_00, 650_00]);
    expect(lateness(statement)).toEqual([{ name: "1–30 days late", amount: 650_00 }]);
    expect(of(books, "2026-12-04", "2026-12-10")).toMatchObject({ before: 1_000_00, after: 700_00, lines: [{ amount: -300_00 }] });
    expect(lateness(of(books, "2026-12-04", "2026-12-10"))).toEqual([{ name: "Not due yet", amount: 700_00 }]);
    expect(of(books, "2026-11-01", "2026-11-30")).toMatchObject({ before: 0, after: 0, lines: [], documents: [] });
  });

  it("says nothing of a mistake that was put right in the same days, and both parts where that fell between two", () => {
    const books = account();
    const paymentId = books.invoices.find(({ id }) => id === "i1")?.payments[0]?.id ?? "";
    const fixed = done(books, { type: "reverse_payment", ...ON, revision: 2, paymentId }, "2026-12-20");
    expect(told(fixed, "2026-12-01", "2026-12-24")).toHaveLength(1);
    expect(told(fixed, "2026-12-01", "2026-12-10")).toHaveLength(2);
    expect(told(fixed, "2026-12-10", "2026-12-24")).toEqual([["2026-12-20", expect.stringMatching(/^Payment taken back, invoice/), 300_00]]);
    expect(of(fixed, "2026-12-10", "2026-12-24")).toMatchObject({ before: 700_00, after: 1_000_00 });
  });

  it("ends with what the aging report has, on every day and for every customer", () => {
    const books = account();
    for (let to: IsoDate = "2026-09-25"; to <= TODAY; to = addDays(to, 3)) {
      const aging = agingOf(books, "receivables", to);
      for (const { id } of books.customers) {
        const statement = statementOf(books, id, addDays(to, -20), to, TODAY);
        const owed = sumBy(aging.documents.filter(({ partyId }) => partyId === id), ({ left }) => left);
        expect([to, id, statement.after, sumBy(statement.documents, ({ left }) => left)]).toEqual([to, id, owed, owed]);
        expect(statement.before).toBe(statementOf(books, id, addDays(to, -60), addDays(to, -21), TODAY).after);
      }
    }
  });

  it("is for days that have begun, a year of them at most", () => {
    expect(spanProblem("2026-12-02", "2026-12-01", TODAY)).toBe("The first day is after the last.");
    expect(spanProblem("2026-12-25", "2026-12-31", TODAY)).toBe("These days are still to come.");
    expect(spanProblem("2025-12-01", "2026-12-02", TODAY)).toBe("A statement is for a year at most.");
    expect([spanProblem("2024-01-01", "2024-12-31", TODAY), spanProblem(TODAY, TODAY, TODAY)]).toEqual([undefined, undefined]);
  });

  it("is a file that no spreadsheet runs", () => {
    const text = statementCsv(of(account(), "2026-12-01", TODAY), "=Quay").split("\r\n");
    expect(text[0]).toBe('"Customer","Date","What","Due","Amount","Balance"');
    expect(text[1]).toBe('"\'=Quay","2026-12-01","Owed before","","","0.00"');
    expect(text[2]).toMatch(/^"'=Quay","2026-12-02","Invoice \d+","2026-12-16","1000.00","1000.00"$/);
    expect(text[3]).toMatch(/"-300.00","700.00"$/);
    expect(text[4]).toBe('"\'=Quay","2026-12-24","Owed after","","","700.00"');
  });
});
