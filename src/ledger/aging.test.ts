import { describe, expect, it } from "vitest";
import { TODAY } from "@/data/clock";
import { sampleBooks } from "@/data/seed";
import { BUCKETS, type AgedDocument, type Aging, agingCsv, agingOf, bucketOf, partiesOf, unexplained } from "./aging";
import { type IsoDate, addDays } from "./calendar";
import { applyCommand } from "./commands";
import { cents, sumBy } from "./money";

const document = (changes: Partial<AgedDocument>): AgedDocument => ({ kind: "bill", id: "b", partyId: "v", number: "1", on: "2026-11-01", dueDate: "2026-12-01", left: cents(100), ...changes });

describe("aging", () => {
  it.each([
    ["2026-11-30", "Not due"], ["2026-12-01", "Not due"], ["2026-12-02", "1–30"], ["2026-12-31", "1–30"], ["2027-01-01", "31–60"],
    ["2027-01-30", "31–60"], ["2027-01-31", "61–90"], ["2027-03-01", "61–90"], ["2027-03-02", "Over 90"], ["2028-01-01", "Over 90"],
  ] as const)("on %s, what was due on December 1 is under %s", (on, name) => {
    expect(BUCKETS[bucketOf(document({}), on) ?? -1]).toBe(name);
  });

  it("puts a credit under no number of days", () => {
    expect(bucketOf(document({ kind: "credit" }), "2028-01-01")).toBeNull();
  });

  it("comes to what the accounts hold, on every day of the sample", () => {
    const books = sampleBooks();
    for (let on: IsoDate = "2026-09-25"; on <= "2027-01-05"; on = addDays(on, 1)) {
      for (const side of ["receivables", "payables"] as const) {
        const aging = agingOf(books, side, on);
        expect([on, side, unexplained(aging)]).toEqual([on, side, 0]);
      }
    }
  });

  it("moves a credit onto a bill without changing the total", () => {
    const books = sampleBooks();
    const credit = books.vendorCredits[0];
    const bill = books.bills.find(({ vendorId, paid, voided }) => vendorId === credit?.vendorId && paid === 0 && !voided);
    if (!credit || !bill) throw new Error("The sample changed");
    const before = agingOf(books, "payables", TODAY);
    const used = applyCommand(books, { type: "use_vendor_credit", creditId: credit.id, revision: credit.revision, billId: bill.id, amount: cents(5_000) }, { actorId: "elena", now: `${TODAY}T12:00:00Z` });
    if (!used.ok) throw new Error(used.error.message);
    const after = agingOf(used.value.books, "payables", TODAY);
    const left = (aging: Aging, id: string) => aging.documents.find((one) => one.id === id)?.left ?? 0;
    expect([after.balance, left(after, bill.id), left(after, credit.id)]).toEqual([before.balance, left(before, bill.id) - 5_000, left(before, credit.id) + 5_000]);
    expect(agingOf(used.value.books, "payables", addDays(TODAY, -1))).toEqual(agingOf(books, "payables", addDays(TODAY, -1)));
  });

  it("writes a line for each document, and no name a spreadsheet would run", () => {
    const aging: Aging = { side: "payables", on: "2026-12-31", balance: cents(80), documents: [document({}), document({ id: "c", kind: "credit", left: cents(-20), number: "=1+1" })] };
    const text = agingCsv(aging, partiesOf(aging, [{ id: "v", name: "+Acme" }]));
    expect(text.split("\r\n")).toEqual([
      '"Vendor","Type","Number","Date","Due","Days late","Column","Left"',
      '"\'+Acme","Bill","1","2026-11-01","2026-12-01","30","1–30","1.00"',
      '"\'+Acme","Credit","\'=1+1","2026-11-01","","","Unused credits","-0.20"',
      '"Total","","","","","","","0.80"', "",
    ]);
    expect(sumBy(aging.documents, ({ left }) => left)).toBe(aging.balance);
  });
});
