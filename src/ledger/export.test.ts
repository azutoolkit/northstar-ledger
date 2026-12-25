import { describe, expect, it } from "vitest";
import { type AccountCode, SYSTEM_CHART } from "./accounts";
import type { IsoDate } from "./calendar";
import { daysBefore, startingBalances } from "./export";
import { journalCsv } from "./journal-csv";
import { type JournalEntry, type SourceType, credit, debit } from "./journal";
import { cents } from "./money";
import { totalsOf } from "./statements";

const entry = (number: number, on: string, from: AccountCode, to: AccountCode, amount: number, type: SourceType = "BANK", more: Partial<JournalEntry> = {}): JournalEntry => ({
  id: `je-${number}`, number, postingDate: on as IsoDate, source: { type, id: "x" }, description: "Beans", lines: [debit(to, cents(amount)), credit(from, cents(amount))],
  actorId: "p", idempotencyKey: `k-${number}`, postedAt: `${on}T10:00:00Z`, ...more,
});

const balancesAt = (journal: readonly JournalEntry[], firstDay: string) => {
  const { month, year } = daysBefore(firstDay as IsoDate);
  const all = startingBalances(SYSTEM_CHART, totalsOf(journal, month.from, month.to), year && totalsOf(journal, year.from, year.to));
  return Object.fromEntries(Object.entries(all).filter(([, amount]) => amount !== 0));
};

describe("what other software must hold before the first entry", () => {
  const journal = [
    entry(1, "2025-06-01", "4010", "1010", 700),
    entry(2, "2025-07-01", "1010", "5020", 200),
    entry(3, "2026-02-01", "4010", "1010", 50),
    entry(4, "2026-03-01", "4010", "1010", 9),
  ];

  it("keeps this year's result in its accounts, and the years before in retained earnings", () => {
    expect(balancesAt(journal, "2026-03-01")).toEqual({ "1010": 550, "3020": -500, "4010": -50 });
  });

  it("has no result of a year that is over", () => {
    expect(balancesAt([...journal, entry(5, "2026-12-31", "1010", "5020", 9)], "2027-01-01")).toEqual({ "1010": 550, "3020": -550 });
    expect(balancesAt(journal, "2026-01-01")).toEqual({ "1010": 500, "3020": -500 });
  });

  it("counts opening balances of the first day as there already", () => {
    const opened = [entry(1, "2026-03-01", "3010", "1010", 900, "OPENING"), entry(2, "2026-03-01", "4010", "1010", 5)];
    expect(balancesAt(opened, "2026-03-01")).toEqual({ "1010": 900, "3010": -900 });
  });

  it("keeps what opening balances say about this year in this year", () => {
    const opened = [entry(1, "2026-06-01", "4010", "1010", 500, "OPENING"), entry(2, "2026-06-09", "4010", "1010", 5)];
    expect(balancesAt(opened, "2026-06-01")).toEqual({ "1010": 500, "4010": -500 });
    expect(balancesAt(opened, "2026-07-01")).toEqual({ "1010": 505, "4010": -505 });
    expect(balancesAt(opened, "2027-01-01")).toEqual({ "1010": 505, "3020": -505 });
  });
});

describe("the journal as a file", () => {
  it("has every line in the order of the numbers, and nothing a spreadsheet would run", () => {
    const first = entry(1, "2026-03-01", "4010", "1010", 123456, "BANK", { description: '=HYPERLINK("x")' });
    const back = entry(2, "2026-03-02", "1010", "4010", 123456, "REVERSAL", { description: "Reversal, of 1", reversesId: "je-1" });
    expect(journalCsv(SYSTEM_CHART, [back, first, entry(3, "2026-04-01", "1010", "4010", 1)], "2026-03-01" as IsoDate, "2026-03-31" as IsoDate).split("\r\n")).toEqual([
      '"Date","Entry","Account number","Account","Debit","Credit","Description","Takes back entry"',
      `"2026-03-01","1","1010","Cash","1234.56","","'=HYPERLINK(""x"")",""`,
      `"2026-03-01","1","4010","Sales Revenue","","1234.56","'=HYPERLINK(""x"")",""`,
      '"2026-03-02","2","4010","Sales Revenue","1234.56","","Reversal, of 1","1"',
      '"2026-03-02","2","1010","Cash","","1234.56","Reversal, of 1","1"',
      "",
    ]);
  });
});
