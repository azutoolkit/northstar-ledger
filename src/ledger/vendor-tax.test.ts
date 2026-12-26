import { describe, expect, it } from "vitest";
import { sampleBooks } from "@/data/seed";
import type { BankLine, BillPayment } from "./bank";
import type { Bill, Vendor } from "./books";
import type { IsoDate } from "./calendar";
import { type Cents, cents } from "./money";
import { FORM_COLUMNS, formLimit, formReport, formsCsv, vendorPaymentsOf, vendorTotalsOf } from "./vendor-tax";

const vendor = (id: string, more: Partial<Vendor> = {}): Vendor => ({ id, name: id, bankLast4: "", bankChanges: [], ...more });
const bill = (id: string, vendorId: string, more: Partial<Bill> = {}): Bill => ({
  id, vendorId, number: id, billDate: "2026-01-05", dueDate: "2026-02-04", amount: cents(1_000_000), paid: cents(0), account: "5040", voided: false, entryId: "je", revision: 1, ...more,
});
const paid = (billId: string, on: IsoDate, amount: number, more: Partial<BillPayment> = {}): BillPayment => ({ id: `${billId}-${on}-${amount}`, billId, on, amount: cents(amount), entryId: "je", ...more });

const books = (vendors: readonly Vendor[], bills: readonly Bill[], billPayments: readonly BillPayment[]) => ({ vendors, bills, billPayments, vendorCredits: [], bankLines: [] as readonly BankLine[] });
const paidIn = (year: number, payments: readonly BillPayment[]): Cents | undefined => vendorTotalsOf(books([vendor("a")], [bill("b", "a")], payments), year).vendors[0]?.paid;

describe("1099 totals", () => {
  it("count a payment in the year it was made, whatever the bill says", () => {
    const payments = [paid("b", "2025-12-31", 100), paid("b", "2026-01-01", 20), paid("b", "2026-12-31", 3), paid("b", "2027-01-01", 4000)];
    expect([2025, 2026, 2027].map((year) => paidIn(year, payments))).toEqual([100, 23, 4000]);
  });

  it("count what the bank shows by its day there, also when December was locked before it was matched", () => {
    const line = (how: "bills" | "clearing"): BankLine => ({
      id: "l", on: "2026-12-30", amount: cents(-70), description: "ACH", revision: 2,
      match: { how: how === "bills" ? { kind: "bills", allocations: [{ billId: "b", amount: cents(70) }] } : { kind: "clearing", itemIds: ["p"], acceptFee: false }, by: "maya", at: "2027-01-20T10:00:00Z", entryIds: [], createdPayments: [] },
    });
    const late = { ...books([vendor("a")], [bill("b", "a")], [paid("b", "2027-01-20", 70, { bankLineId: "l" })]) };
    expect([2026, 2027].map((year) => vendorTotalsOf({ ...late, bankLines: [line("bills")] }, year).vendors[0]?.paid)).toEqual([70, undefined]);
    expect(vendorPaymentsOf({ ...late, bankLines: [line("bills")] }, "a", 2026)[0]?.on).toBe("2026-12-30");
    // A payment written down before the bank showed it keeps its own day.
    expect([2026, 2027].map((year) => vendorTotalsOf({ ...late, bankLines: [line("clearing")] }, year).vendors[0]?.paid)).toEqual([undefined, 70]);
  });

  it("leave out what came back, even in the next year", () => {
    expect(paidIn(2026, [paid("b", "2026-12-30", 100, { returnedOn: "2027-01-04" }), paid("b", "2026-12-30", 5)])).toBe(5);
  });

  it("follow the limit of each year", () => {
    expect([2024, 2025, 2026, 2027].map((year) => formLimit(year))).toEqual([
      { amount: 60_000, isKnown: true }, { amount: 60_000, isKnown: true }, { amount: 200_000, isKnown: true }, { amount: 210_000, isKnown: true },
    ]);
    expect(formLimit(2028).isKnown).toBe(false);
  });

  it("reach the limit with exactly that much, and not with a cent less or with a card", () => {
    const vendors = ["exact", "less", "card"].map((id) => vendor(id, { taxForm: "SERVICES" }));
    const payments = [paid("exact-1", "2026-03-01", 200_000), paid("less-1", "2026-03-01", 199_999), paid("card-1", "2026-03-01", 199_999), paid("card-1", "2026-04-01", 1, { byCard: true })];
    const report = formReport(vendors, vendorTotalsOf(books(vendors, vendors.map(({ id }) => bill(`${id}-1`, id)), payments), 2026));
    expect(report.marked.map(({ vendor: { id }, counted, reaches }) => [id, counted, reaches])).toEqual([["exact", 200_000, true], ["card", 199_999, false], ["less", 199_999, false]]);
  });

  it("ask about vendors nobody decided on, when they were paid for what forms are for", () => {
    const vendors = [vendor("services"), vendor("goods"), vendor("own"), vendor("split"), vendor("older"), vendor("decided", { taxForm: "NONE" })];
    const bills = [
      bill("s", "services"), bill("g", "goods", { account: "1040" }), bill("o", "own", { account: "6100" as Bill["account"] }),
      bill("p", "split", { account: "5050", split: [{ account: "5050", amount: cents(1) }, { account: "5020", amount: cents(1) }] }), bill("x", "older", { account: "5050", opening: true }), bill("d", "decided"),
    ];
    const report = formReport(vendors, vendorTotalsOf(books(vendors, bills, bills.map(({ id }) => paid(id, "2026-05-05", 500))), 2026));
    expect(report.toCheck.map((row) => row.vendor.id).toSorted()).toEqual(["older", "own", "services", "split"]);
    expect(report.marked).toEqual([]);
  });

  it("agree with the sample's payments counted by hand", () => {
    const sample = sampleBooks();
    const { limit, marked, toCheck } = formReport(sample.vendors, vendorTotalsOf(sample, 2026));
    // Three rents of 6,200.00, and one bill of the studio.
    expect(marked.map(({ vendor: { id }, counted, reaches, missing }) => ({ id, counted, reaches, missing }))).toEqual([
      { id: "harbor", counted: 1_860_000, reaches: true, missing: [] }, { id: "saltbox", counted: 95_000, reaches: false, missing: ["address", "tax number"] },
    ]);
    expect(toCheck.map(({ vendor: { id }, counted }) => [id, counted])).toEqual([["alder", 150_000]]);
    expect(limit.amount).toBe(200_000);
    expect(vendorPaymentsOf(sample, "harbor", 2026).map(({ on }) => on)).toEqual(["2026-10-01", "2026-11-02", "2026-12-02"]);
    expect(vendorPaymentsOf(sample, "harbor", 2027)).toEqual([]);
  });

  it("go into a spreadsheet without the whole number, and without a formula", () => {
    const vendors = [vendor("a", { name: "=1+1", taxForm: "RENT", legalName: "Ada", taxNumberKind: "PERSON", taxNumberLast4: "6789", address: "1 Mill Lane\nSalem" })];
    const file = formsCsv(2026, formReport(vendors, vendorTotalsOf(books(vendors, [bill("b", "a")], [paid("b", "2026-02-02", 250_050)]), 2026)).marked);
    expect(file.split("\r\n")).toEqual([
      FORM_COLUMNS.map((name) => `"${name}"`).join(","),
      `"2026","1099-MISC","Ada","'=1+1","ends in 6789","a person","1 Mill Lane, Salem","","2500.50","0.00","0.00","yes"`, "",
    ]);
  });
});
