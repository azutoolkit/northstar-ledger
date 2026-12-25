import { describe, expect, it } from "vitest";
import { NOW, TODAY } from "@/data/clock";
import { sampleBooks } from "@/data/seed";
import { Walker } from "@/data/walker";
import { SYSTEM_CHART } from "./accounts";
import { applyCommand } from "./commands";
import { type JournalEntry, balanceOf, credit, debit } from "./journal";
import { cents } from "./money";
import { neighbour, readSpan, spanAround, spanKey, spanName } from "./spans";
import { type SpanTotals, fill, netIncome, statementsCsv, statementsOf, totalsOf } from "./statements";

const amount = (title: string, label: string, totals: SpanTotals): number | undefined => {
  const statement = statementsOf(SYSTEM_CHART).find((one) => one.title === title);
  return statement && fill(statement, totals).flatMap(({ rows, total }) => [...rows, total]).find((row) => row.label === label)?.now;
};

describe("spans", () => {
  it("are read as they are written", () => {
    for (const key of ["2026-12", "2026-Q4", "2026", "2026-12-03_2026-12-24"]) expect(readSpan(key)).not.toBeNull();
    for (const key of ["2026-12", "2026-Q4", "2026", "2026-12-03_2026-12-24"]) expect(spanKey(readSpan(key) ?? spanAround("month", TODAY))).toBe(key);
    for (const key of ["", "2026-13", "2026-Q5", "26", "2026-12-24_2026-12-03", "2026-02-30_2026-03-01", "2026-01-01_2026-01-02_x"]) expect(readSpan(key)).toBeNull();
  });

  it("know their neighbours over the turn of a year", () => {
    expect(neighbour(spanAround("month", "2026-01-31"))).toMatchObject({ from: "2025-12-01", to: "2025-12-31" });
    expect(neighbour(spanAround("quarter", "2026-12-24"), -1)).toMatchObject({ from: "2027-01-01", to: "2027-03-31" });
    expect(neighbour(spanAround("year", "2024-02-29"))).toMatchObject({ from: "2023-01-01", to: "2023-12-31" });
    expect(neighbour({ kind: "days", from: "2026-03-01", to: "2026-03-10" })).toMatchObject({ from: "2026-02-19", to: "2026-02-28" });
    expect(spanName(spanAround("quarter", TODAY))).toBe("October to December 2026");
  });
});

describe("the statements", () => {
  it("agree with each other and with the ledger, whatever was posted", () => {
    for (let seed = 1; seed <= 8; seed += 1) {
      const walker = new Walker(seed);
      let books = sampleBooks();
      for (let step = 0; step < 60; step += 1) {
        const applied = applyCommand(books, walker.next(books), { actorId: walker.actor(), now: NOW });
        if (applied.ok) books = applied.value.books;
      }
      for (const key of ["2026-09", "2026-11", "2026-12", "2026-Q3", "2026-Q4", "2026", "2027", "2026-10-10_2026-11-17"]) {
        const span = readSpan(key);
        if (!span) throw new Error(key);
        const totals = totalsOf(books.journal, span.from, span.to);
        expect(amount("Balance sheet", "Total assets", totals)).toBe(amount("Balance sheet", "Total liabilities and equity", totals));
        expect(amount("Cash flow", "Cash at the end", totals)).toBe(amount("Balance sheet", "Cash", totals));
      }
      const year = totalsOf(books.journal, "2026-01-01", "2026-12-31");
      expect(amount("Balance sheet", "Cash", year)).toBe(balanceOf(books, "1010"));
      expect(amount("Balance sheet", "Profit this year", year)).toBe(netIncome.of(year));
    }
  });

  const [template] = sampleBooks().journal;
  if (!template) throw new Error("The sample has no entries");
  const entry = (id: string, postingDate: JournalEntry["postingDate"], lines: JournalEntry["lines"], type: JournalEntry["source"]["type"] = "BANK", reversesId?: string): JournalEntry => ({
    ...template, id, postingDate, lines, source: { type, id }, ...(reversesId ? { reversesId } : {}),
  });
  const sale = [debit("1010", cents(100)), credit("4010", cents(100))];

  it("move last year's profit to earlier profit when the year turns", () => {
    const journal = [entry("a", "2025-12-31", sale), entry("b", "2026-01-01", sale)];
    const totals = totalsOf(journal, "2026-01-01", "2026-01-31");
    expect(amount("Balance sheet", "Earlier profit", totals)).toBe(100);
    expect(amount("Balance sheet", "Profit this year", totals)).toBe(100);
    expect(netIncome.of(totals)).toBe(100);
  });

  it("count opening balances as there from the first morning, and not at all once they are taken back", () => {
    const opening = entry("o", "2026-07-01", sale, "OPENING");
    const totals = totalsOf([opening, entry("b", "2026-07-02", sale)], "2026-07-01", "2026-07-31");
    expect(netIncome.of(totals)).toBe(100);
    expect(amount("Cash flow", "Cash at the start", totals)).toBe(100);
    expect(amount("Balance sheet", "Earlier profit", totals)).toBe(100);
    const back = entry("r", "2026-07-01", [debit("4010", cents(100)), credit("1010", cents(100))], "REVERSAL", "o");
    expect(totalsOf([opening, back], "2026-07-01", "2026-07-31")).toMatchObject({ brought: { "1010": 0, "4010": 0 }, moved: {}, earlier: 0 });
  });

  it("go into a spreadsheet as plain numbers", () => {
    const totals = totalsOf([entry("a", "2026-12-01", [debit("1010", cents(123456)), credit("4010", cents(123456))])], "2026-12-01", "2026-12-31");
    const csv = statementsCsv(SYSTEM_CHART, { now: "December 2026" }, totals);
    expect(csv).toContain('"Income statement","Revenue","4010","Sales Revenue","1234.56"\r\n');
    expect(csv.split("\r\n")[0]).toBe('"Statement","Part","Account","Line","December 2026"');
  });
});
