import * as fc from "fast-check";
import { describe, expect, it } from "vitest";
import { NOW } from "@/data/clock";
import { sampleBooks } from "@/data/seed";
import { SYSTEM_CHART, type AccountCode } from "./accounts";
import { type Books, type Proposal, amountDue, findById } from "./books";
import { type Command, applyCommand } from "./commands";
import { balanceOf, checkLines, totalCredit, totalDebit } from "./journal";
import { cents, subtract, sumBy } from "./money";
import { assess } from "./policy";
import { creditLeft } from "./vendor-credits";

const sample = sampleBooks();
const run = (books: Books, command: Command, actorId = "elena") => applyCommand(books, command, { actorId, now: NOW });
const must = (books: Books, command: Command, actorId = "elena") => {
  const result = run(books, command, actorId);
  if (!result.ok) throw new Error(`${result.error.code}: ${result.error.message}`);
  return result.value;
};
const codeOf = (books: Books, command: Command, actorId = "elena") => {
  const result = run(books, command, actorId);
  return result.ok ? result.value.outcome.kind : result.error.code;
};
const get = (books: Books, id: string): Proposal => {
  const proposal = findById(books.proposals, id);
  if (!proposal) throw new Error(id);
  return proposal;
};
const approve = (books: Books, proposalId: string, more: Partial<Extract<Command, { type: "approve" }>> = {}): Command => ({
  type: "approve", proposalId, revision: get(books, proposalId).revision, ...more,
});
const undo = (books: Books, proposalId: string): Command => ({ type: "undo", proposalId, revision: get(books, proposalId).revision });

function expectSound(books: Books) {
  const lines = books.journal.flatMap((entry) => entry.lines);
  expect(totalDebit(lines)).toBe(totalCredit(lines));
  for (const entry of books.journal) expect(checkLines(entry.lines).ok).toBe(true);
  expect(balanceOf(books, "2010")).toBe(subtract(sumBy(books.bills, amountDue), sumBy(books.vendorCredits, creditLeft)));
}

describe("the sample books", () => {
  it("balance, and payables equal the open bills", () => expectSound(sample));
  it("have no overdrawn or unsettled account", () => {
    for (const { code } of SYSTEM_CHART) expect(balanceOf(sample, code)).toBeGreaterThanOrEqual(0);
  });
  it("hold one proposal for each reason to look", () => {
    const tiers = sample.proposals.map((proposal) => [proposal.id, assess(sample, proposal).tier, assess(sample, proposal).stops.map((s) => s.kind).join()]);
    expect(tiers).toEqual([
      ["p-loom", 1, ""],
      ["p-brightline-auto", 1, ""],
      ["p-tidewater-dup", 3, "duplicate"],
      ["p-brightline-bank", 3, "bank"],
      ["p-alder-period", 3, "period"],
      ["p-meridian", 2, ""],
      ["p-northline", 2, ""],
      ["p-vesper", 2, ""],
      ["p-cascadia", 2, ""],
      ["p-cascadia-credit", 2, ""],
      ["p-tidewater", 2, ""],
      ["p-quill", 2, ""],
    ]);
  });
});

describe("approving", () => {
  it("posts the entry and the bill", () => {
    const { books, outcome } = must(sample, approve(sample, "p-meridian"));
    expect(outcome.kind).toBe("posted");
    expect(books.journal.at(-1)?.lines).toEqual([
      { account: "5080", debit: 128450, credit: 0 },
      { account: "2010", debit: 0, credit: 128450 },
    ]);
    expectSound(books);
  });

  it("refuses a second decision and one made on an older version", () => {
    const command = approve(sample, "p-meridian");
    const { books } = must(sample, command);
    expect(codeOf(books, command)).toBe("already_decided");
    const reopened = must(books, undo(books, "p-meridian")).books;
    expect(codeOf(reopened, command)).toBe("stale");
  });

  it("uses corrected terms, and refuses a zero amount", () => {
    const { amount: _amount, ...terms } = get(sample, "p-quill");
    const fixed = must(sample, approve(sample, "p-quill", { terms: { ...terms, amount: cents(14240) } })).books;
    expect(fixed.bills.at(-1)?.amount).toBe(14240);
    expect(codeOf(sample, approve(sample, "p-quill", { terms: { ...terms, amount: cents(0) } }))).toBe("invalid_input");
  });
});

it("never charges a bill to an account that only the ledger posts to", () => {
  const terms = { ...get(sample, "p-meridian"), account: "2010" as const };
  expect(codeOf(sample, approve(sample, "p-meridian", { terms }))).toBe("invalid_input");
});

describe("hard stops", () => {
  it("never approves a duplicate", () => {
    expect(codeOf(sample, approve(sample, "p-tidewater-dup", { bankVerified: true }))).toBe("duplicate_bill");
  });

  it("approves new bank details only once confirmed, then remembers them", () => {
    expect(codeOf(sample, approve(sample, "p-brightline-bank"))).toBe("bank_unverified");
    const { books } = must(sample, approve(sample, "p-brightline-bank", { bankVerified: true }));
    const { books: posted } = must(books, approve(books, "p-brightline-bank"), "tom");
    expect(findById(posted.vendors, "brightline")?.bankLast4).toBe("7731");
  });

  it("needs a date in an open period", () => {
    expect(codeOf(sample, approve(sample, "p-alder-period"))).toBe("period_closed");
    const terms = { ...get(sample, "p-alder-period"), postingDate: "2026-12-24" } as const;
    expect(codeOf(sample, approve(sample, "p-alder-period", { terms }))).toBe("posted");
  });
});

describe("two approvals", () => {
  it("posts nothing until a second person agrees", () => {
    const first = must(sample, approve(sample, "p-cascadia"));
    expect(first.outcome.kind).toBe("awaiting_second");
    expect(first.books.journal).toBe(sample.journal);
    expect(codeOf(first.books, approve(first.books, "p-cascadia"))).toBe("same_approver");
    expect(codeOf(first.books, approve(first.books, "p-cascadia"), "tom")).toBe("posted");
  });

  it("starts over when the second person changes the terms", () => {
    const terms = { ...get(sample, "p-vesper"), amount: cents(1900000) };
    const { outcome, books } = must(sample, approve(sample, "p-vesper", { terms }));
    expect(outcome.kind).toBe("awaiting_second");
    expect(get(books, "p-vesper").approvals.map((approval) => approval.by)).toEqual(["elena"]);
  });

  it("takes back only your own approval", () => {
    expect(codeOf(sample, undo(sample, "p-vesper"))).toBe("already_decided");
    expect(get(must(sample, undo(sample, "p-vesper"), "tom").books, "p-vesper").approvals).toEqual([]);
  });
});

describe("undoing", () => {
  it("reverses with a new entry and leaves the old one as it was", () => {
    const { books } = must(sample, approve(sample, "p-meridian"));
    const posted = books.journal.at(-1);
    const undone = must(books, undo(books, "p-meridian")).books;
    expect(undone.journal.at(-2)).toBe(posted);
    expect(undone.journal.at(-1)?.reversesId).toBe(posted?.id);
    expect(get(undone, "p-meridian").status).toBe("PENDING");
    expect(codeOf(undone, approve(undone, "p-meridian"))).toBe("posted");
    expectSound(undone);
  });

  it("reverses an unpaid bill from the ledger once, and never a paid one", () => {
    const entryId = sample.bills.find((bill) => bill.number === "SB-219")?.entryId ?? "";
    const { books } = must(sample, { type: "reverse", entryId });
    expectSound(books);
    expect(codeOf(books, { type: "reverse", entryId })).toBe("not_reversible");
    const paid = sample.bills.find((bill) => bill.paid > 0)?.entryId ?? "";
    expect(codeOf(sample, { type: "reverse", entryId: paid })).toBe("not_reversible");
  });

  it("needs a reason to reject, and can take a rejection back", () => {
    const rejecting = (reason: string): Command => ({ type: "reject", proposalId: "p-quill", revision: 1, reason });
    expect(codeOf(sample, rejecting("  "))).toBe("invalid_input");
    const { books } = must(sample, rejecting("Wrong total"));
    expect(get(must(books, undo(books, "p-quill")).books, "p-quill").rejection).toBeUndefined();
  });
});

describe("any sequence of decisions", () => {
  const ids = sample.proposals.map((proposal) => proposal.id);
  const step = fc.record({
    kind: fc.constantFrom("approve", "edit", "reject", "undo", "reverse"),
    id: fc.constantFrom(...ids),
    actor: fc.constantFrom("elena", "tom"),
    amount: fc.integer({ min: -100, max: 2_000_000 }),
    account: fc.constantFrom<AccountCode>("5010", "5050", "1040"),
    verified: fc.boolean(),
    entry: fc.nat({ max: 200 }),
  });

  it("keeps the books balanced, payables equal to open bills, and history untouched", () => {
    fc.assert(
      fc.property(fc.array(step, { maxLength: 25 }), (steps) => {
        let books = sample;
        for (const { kind, id, actor, amount, account, verified, entry } of steps) {
          const proposal = get(books, id);
          const base = { proposalId: id, revision: proposal.revision };
          const command: Command =
            kind === "reject"
              ? { type: "reject", ...base, reason: "No" }
              : kind === "undo"
                ? { type: "undo", ...base }
                : kind === "reverse"
                  ? { type: "reverse", entryId: `je-${entry}` }
                  : {
                      type: "approve", ...base, bankVerified: verified,
                      ...(kind === "edit" ? { terms: { ...proposal, amount: cents(amount), account, postingDate: "2026-12-20" } } : {}),
                    };
          const result = run(books, command, actor);
          if (!result.ok) continue;
          const next = result.value.books;
          expect(next.journal.slice(0, books.journal.length)).toEqual(books.journal);
          const live = next.bills.filter((bill) => !bill.voided).map((bill) => `${bill.vendorId}/${bill.number.toLowerCase()}`);
          expect(new Set(live).size).toBe(live.length);
          books = next;
        }
        expectSound(books);
      }),
      { numRuns: 200 },
    );
  });
});
