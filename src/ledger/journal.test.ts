import { describe, expect, it } from "vitest";
import { type EntryDraft, type Ledger, checkLines, credit, debit, post } from "./journal";
import { ZERO, cents } from "./money";

const periods = [
  { start: "2026-11-01", end: "2026-11-30", status: "LOCKED" },
  { start: "2026-12-01", end: "2026-12-31", status: "OPEN" },
] as const;

const draft: EntryDraft = {
  postingDate: "2026-12-10",
  source: { type: "BILL", id: "b1" },
  description: "Test",
  lines: [debit("5010", cents(500)), credit("2010", cents(500))],
  actorId: "elena",
  idempotencyKey: "k1",
};
const empty: Ledger = { journal: [], periods, balances: {}, lastEntry: 0 };
const now = "2026-12-10T10:00:00Z";
const codeOf = (change: Partial<EntryDraft>) => {
  const result = post(empty, { ...draft, ...change }, now);
  return result.ok ? "posted" : result.error.code;
};

describe("posting", () => {
  it("posts a balanced entry in an open period", () => expect(codeOf({})).toBe("posted"));
  it("refuses unequal totals", () =>
    expect(codeOf({ lines: [debit("5010", cents(500)), credit("2010", cents(499))] })).toBe("unbalanced"));
  it("refuses no lines and one line", () => {
    expect(codeOf({ lines: [] })).toBe("invalid_line");
    expect(codeOf({ lines: [debit("5010", cents(1))] })).toBe("invalid_line");
  });
  it("refuses a line with both sides, neither side or a negative side", () => {
    const both = { account: "5010", debit: cents(5), credit: cents(5) } as const;
    const neither = { account: "5010", debit: ZERO, credit: ZERO } as const;
    const negative = { account: "5010", debit: cents(-5), credit: ZERO } as const;
    for (const line of [both, neither, negative]) expect(checkLines([line, line]).ok).toBe(false);
  });
  it.each(["2026-11-30", "2027-01-01"] as const)("refuses %s, outside the open period", (postingDate) =>
    expect(codeOf({ postingDate })).toBe("period_closed"));

  it("posts the same key once", () => {
    const first = post(empty, draft, now);
    if (!first.ok) throw new Error(first.error.message);
    const second = post({ ...empty, ...first.value.ledger }, draft, now);
    expect(second).toEqual({ ok: true, value: first.value });
  });
});
