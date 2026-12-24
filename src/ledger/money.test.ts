import * as fc from "fast-check";
import { describe, expect, it } from "vitest";
import { cents, formatMoney, parseMoney } from "./money";

describe("money", () => {
  it("refuses fractions of a cent", () => {
    expect(() => cents(10.5)).toThrow(RangeError);
    expect(() => cents(Number.MAX_SAFE_INTEGER + 1)).toThrow(RangeError);
  });

  it.each([
    ["1250", 125000],
    ["1,250.5", 125050],
    ["$0.07", 7],
    [" 19.99 ", 1999],
  ])("reads %s", (text, expected) => expect(parseMoney(text)).toBe(expected));

  it.each(["", "abc", "1.234", "12,50", "-5", "1e3", "99999999999999999"])("refuses %s", (text) => {
    expect(parseMoney(text)).toBeNull();
  });

  it("formats with separators and sign", () => {
    expect(formatMoney(cents(123456789))).toBe("1,234,567.89");
    expect(formatMoney(cents(-5))).toBe("-0.05");
    expect(formatMoney(cents(-0))).toBe("0.00");
  });

  it("reads back everything it formats", () => {
    fc.assert(fc.property(fc.nat(), (value) => parseMoney(formatMoney(cents(value))) === value));
  });
});
