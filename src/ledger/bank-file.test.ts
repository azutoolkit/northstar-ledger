import { describe, expect, it } from "vitest";
import { type BankFile, isAccountNumber, isRoutingNumber, writeBankFile } from "./bank-file";
import { isBankingDay, nextBankingDay } from "./banking-days";
import type { IsoDate } from "./calendar";
import { cents } from "./money";

const FILE: BankFile = {
  settings: { bankName: "JPMorgan Chase", routing: "021000021", originId: "1234567890", companyId: "1234567890", companyName: "Meridian Goods, Inc." },
  number: 7, createdOn: "2026-12-24", createdAt: "0930", modifier: "A", payOn: "2026-12-28",
  payments: [
    { holder: "Café Brûlé & Söhne", account: { routing: "011401533", number: "5550042", kind: "CHECKING" }, business: true, amount: cents(123_456), reference: "INV-1" },
    { holder: "Sam Rivera", account: { routing: "091000019", number: "9988776655", kind: "SAVINGS" }, business: false, amount: cents(5_000), reference: "88" },
  ],
};

/** Reads a file by the columns NACHA publishes, counted from 1, without anything the writer uses. */
const at = (line: string, from: number, to: number) => line.slice(from - 1, to);
const linesOf = (file: string) => file.split("\r\n").slice(0, -1);
const only = (lines: readonly string[], type: string) => lines.filter((line) => line.startsWith(type) && line !== "9".repeat(94));

describe("the bank file", () => {
  const lines = linesOf(writeBankFile(FILE));

  it("has lines of 94 characters in blocks of ten", () => {
    expect(new Set(lines.map((line) => line.length))).toEqual(new Set([94]));
    expect(lines.length % 10).toBe(0);
    expect(only(lines, "9").map((line) => Number(at(line, 8, 13)))).toEqual([lines.length / 10]);
  });

  it("starts with who sends it to whom", () => {
    const [header = ""] = lines;
    expect([at(header, 1, 3), at(header, 4, 13), at(header, 14, 23), at(header, 24, 29), at(header, 30, 33), at(header, 34, 34), at(header, 35, 40), at(header, 41, 63).trim(), at(header, 64, 86).trim(), at(header, 87, 94).trim()])
      .toEqual(["101", " 021000021", "1234567890", "261224", "0930", "A", "094101", "JPMORGAN CHASE", "MERIDIAN GOODS INC.", "7"]);
  });

  it("puts companies and people in batches of their own", () => {
    expect(only(lines, "5").map((line) => [at(line, 2, 4), at(line, 5, 20).trim(), at(line, 41, 50), at(line, 51, 53), at(line, 54, 63).trim(), at(line, 70, 75), at(line, 79, 79), at(line, 80, 87), at(line, 88, 94)])).toEqual([
      ["220", "MERIDIAN GOODS I", "1234567890", "CCD", "PAYMENT", "261228", "1", "02100002", "0000001"],
      ["220", "MERIDIAN GOODS I", "1234567890", "PPD", "PAYMENT", "261228", "1", "02100002", "0000002"],
    ]);
  });

  it("says for each payment where it goes and how much", () => {
    expect(only(lines, "6").map((line) => [at(line, 2, 3), at(line, 4, 12), at(line, 13, 29).trim(), Number(at(line, 30, 39)), at(line, 40, 54).trim(), at(line, 55, 76).trim(), at(line, 79, 79), at(line, 80, 94)])).toEqual([
      ["22", "011401533", "5550042", 123_456, "INV-1", "CAFE BRULE & SOHNE", "0", "021000020000001"],
      ["32", "091000019", "9988776655", 5_000, "88", "SAM RIVERA", "0", "021000020000002"],
    ]);
  });

  it("adds up", () => {
    expect(only(lines, "8").map((line) => [Number(at(line, 5, 10)), at(line, 11, 20), Number(at(line, 21, 32)), Number(at(line, 33, 44))])).toEqual([[1, "0001140153", 0, 123_456], [1, "0009100001", 0, 5_000]]);
    expect(only(lines, "9").map((line) => [Number(at(line, 2, 7)), Number(at(line, 14, 21)), at(line, 22, 31), Number(at(line, 32, 43)), Number(at(line, 44, 55))])).toEqual([[2, 2, "0010240154", 0, 128_456]]);
  });

  it("takes the money out as well where the bank wants that", () => {
    const balanced = linesOf(writeBankFile({ ...FILE, settings: { ...FILE.settings, balancedBy: { routing: "021000021", number: "777000", kind: "CHECKING" } } }));
    expect(only(balanced, "5").map((line) => at(line, 2, 4))).toEqual(["200", "200"]);
    expect(only(balanced, "6").filter((line) => at(line, 2, 3) === "27").map((line) => [at(line, 13, 29).trim(), Number(at(line, 30, 39))])).toEqual([["777000", 123_456], ["777000", 5_000]]);
    expect(only(balanced, "9").map((line) => [at(line, 32, 43), at(line, 44, 55)])).toEqual([["000000128456", "000000128456"]]);
  });

  it("refuses an amount it has no room for", () => {
    const [payment] = FILE.payments;
    if (!payment) throw new Error("No payment");
    expect(() => writeBankFile({ ...FILE, payments: [{ ...payment, amount: cents(10_000_000_000) }] })).toThrow(RangeError);
  });
});

describe("numbers of banks and accounts", () => {
  it("are checked", () => {
    expect(["021000021", "011401533", "091000019"].every(isRoutingNumber)).toBe(true);
    expect(["021000012", "000000000", "02100002", "0210000211", "02100002a"].some(isRoutingNumber)).toBe(false);
    expect([isAccountNumber("1234"), isAccountNumber("123"), isAccountNumber("123456789012345678"), isAccountNumber("12 34")]).toEqual([true, false, false, false]);
  });
});

describe("banking days", () => {
  // As the Federal Reserve lists them.
  const HOLIDAYS = [
    "2026-01-01", "2026-01-19", "2026-02-16", "2026-05-25", "2026-06-19", "2026-09-07", "2026-10-12", "2026-11-11", "2026-11-26", "2026-12-25",
    "2027-01-01", "2027-01-18", "2027-02-15", "2027-05-31", "2027-07-05", "2027-09-06", "2027-10-11", "2027-11-11", "2027-11-25",
  ] satisfies readonly IsoDate[];

  it("leave out holidays", () => {
    expect(HOLIDAYS.filter(isBankingDay)).toEqual([]);
  });

  it("make up for a holiday on a Sunday and not for one on a Saturday", () => {
    expect([isBankingDay("2026-07-03"), isBankingDay("2027-06-18"), isBankingDay("2027-12-24"), isBankingDay("2027-07-05")]).toEqual([true, true, true, false]);
  });

  it("skip weekends and holidays to the next one", () => {
    expect([nextBankingDay("2026-12-24"), nextBankingDay("2026-12-28"), nextBankingDay("2027-07-02")]).toEqual(["2026-12-28", "2026-12-29", "2027-07-06"]);
  });
});
