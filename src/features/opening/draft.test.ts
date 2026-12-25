import { SYSTEM_CHART } from "@/ledger/accounts";
import { describe, expect, it } from "vitest";
import { ZERO, cents } from "@/ledger/money";
import { balanceWithEquity, blank, blankDocument, documentFrom, parseBalance, read } from "./draft";

const START = "2026-11-01";
const old = { ...blankDocument(), party: " Harbor Inn ", number: "7", issued: "2026-09-01", dueDate: "2026-10-01", due: "1,200.00" };

describe("opening balances as they are typed", () => {
  it("reads amounts on either side", () => {
    expect(["", "1,250.5", "-3", "(4.00)", "--1", "(1", "x"].map(parseBalance)).toEqual([0, 125_050, -300, -400, null, null, null]);
  });

  it("puts what is missing into Owner's Equity, whichever side is short", () => {
    for (const bank of ["5,000.00", "-5,000.00"]) {
      const typed = { ...blank(START, 501), bank, invoices: [old], bills: [{ ...old, due: "700" }], balances: { "1520": "500.00", "3010": "10.00" } };
      const first = read(SYSTEM_CHART, typed, START);
      expect(first.difference).not.toBe(ZERO);
      const second = read(SYSTEM_CHART, balanceWithEquity(typed, first.difference), START);
      expect(second.difference).toBe(ZERO);
      expect(second.given?.invoices).toEqual([{ customer: "Harbor Inn", number: "7", issueDate: "2026-09-01", dueDate: "2026-10-01", due: 120_000 }]);
    }
  });

  it("names what cannot be read, and still counts what can", () => {
    const wrong = { ...old, key: "wrong", party: "", issued: START, dueDate: "2026-10-01" };
    const { errors, given, lines } = read(SYSTEM_CHART, { ...blank(START, 501), nextInvoice: "0", invoices: [wrong], balances: { "2500": "much" } }, START);
    expect(given).toBeNull();
    expect(lines).toHaveLength(1);
    expect(errors.invoices.get("wrong")).toEqual({ party: "Enter a name", issued: "This is after the start", dueDate: "This is before its date" });
    expect([errors.nextInvoice, errors.balances]).toEqual(["A whole number", { "2500": "Like 1,250.00" }]);
  });

  it("leaves blank what a list did not say", () => {
    expect(documentFrom({ party: "Mill", number: "13", issued: null, due: cents(5) })).toMatchObject({ party: "Mill", email: "", issued: "", dueDate: "", due: "0.05" });
  });
});
