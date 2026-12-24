import * as fc from "fast-check";
import { describe, expect, it } from "vitest";
import { NOW, TODAY } from "@/data/clock";
import { sampleBooks } from "@/data/seed";
import { takenBackBooks } from "@/data/taken-back-books";
import { type BankLine, type BankMatch, cashBalance, unmatchedLines, waitingItems } from "./bank";
import { type Books, findById } from "./books";
import { type Command, applyCommand } from "./commands";
import { invoiceDue, invoiceStatus } from "./invoices";
import { balanceOf, checkLines, combinedLines } from "./journal";
import { suggestMatch } from "./matching";
import { cents, sumBy } from "./money";

const sample = sampleBooks();
const run = (books: Books, command: Command) => applyCommand(books, command, { actorId: "elena", now: NOW });
const must = (books: Books, command: Command) => {
  const result = run(books, command);
  if (!result.ok) throw new Error(`${result.error.code}: ${result.error.message}`);
  return result.value;
};
const lineOf = (books: Books, text: string): BankLine => {
  const line = books.bankLines.findLast((candidate) => candidate.description.includes(text));
  if (!line) throw new Error(text);
  return line;
};
const matching = (line: BankLine, match: BankMatch): Command => ({ type: "match_bank_line", lineId: line.id, revision: line.revision, match });
const undoing = (line: BankLine): Command => ({ type: "unmatch_bank_line", lineId: line.id, revision: line.revision });
const codeOf = (books: Books, command: Command) => {
  const result = run(books, command);
  return result.ok ? "ok" : result.error.code;
};
const suggested = (books: Books, text: string) => {
  const line = lineOf(books, text);
  const suggestion = suggestMatch(books, line);
  if (!suggestion) throw new Error(`No suggestion for ${text}`);
  return { line, suggestion, command: matching(line, suggestion.match) };
};
const withLine = (amount: number, description = "SOMETHING", on = TODAY): Books => ({
  ...sample, bankLines: [...sample.bankLines, { id: "x", on, amount: cents(amount), description, revision: 1 }],
});

function expectReconciled(books: Books) {
  // Whatever separates the bank from the ledger is exactly the lines nobody has explained yet.
  expect(books.bankBalance - cashBalance(books)).toBe(sumBy(unmatchedLines(books), (line) => line.amount));
  const waiting = (side: "in" | "out") => sumBy(waitingItems(books).filter((item) => item.side === side), (item) => item.amount);
  expect(balanceOf(books, "1030")).toBe(waiting("in"));
  expect(balanceOf(books, "2020")).toBe(waiting("out"));
  expect(balanceOf(books, "1020")).toBe(sumBy(books.invoices, invoiceDue));
  for (const entry of books.journal) expect(checkLines(entry.lines).ok).toBe(true);
}

describe("a line the bank took back", () => {
  const books = takenBackBooks();
  const open = lineOf(books, "Taken back by the bank: MONTHLY SERVICE FEE");
  const settled = books.bankLines.find((line) => line.takesBack && findById(books.bankLines, line.takesBack)?.match);
  if (!settled) throw new Error("No matched line was taken back");

  it("cancels it out, and posts nothing", () => {
    const suggestion = suggestMatch(books, open);
    expect(suggestion).toMatchObject({ match: { kind: "cancel", lineId: open.takesBack }, isExact: false });
    if (!suggestion) return;
    const done = must(books, matching(open, suggestion.match));
    expect(done.books.journal).toEqual(books.journal);
    expectReconciled(done.books);
    const both = done.books.bankLines.filter((line) => line.id === open.id || line.id === open.takesBack);
    expect(both.map((line) => line.match?.how.kind)).toEqual(["cancel", "cancel"]);
    for (const line of both) {
      const undone = must(done.books, undoing(line)).books;
      expect(unmatchedLines(undone)).toHaveLength(unmatchedLines(books).length);
    }
  });

  it("waits while the first is matched, and is never taken for a payment", () => {
    expect(suggestMatch(books, settled)).toBeNull();
    expect(codeOf(books, matching(settled, { kind: "cancel", lineId: settled.takesBack ?? "" }))).toBe("wrong_state");
    const taken = findById(books.bankLines, settled.takesBack ?? "");
    if (!taken) throw new Error("The line is gone");
    const freed = must(books, undoing(taken)).books;
    expect(suggestMatch(freed, settled)?.match).toEqual({ kind: "cancel", lineId: taken.id });
    expectReconciled(must(freed, matching(settled, { kind: "cancel", lineId: taken.id })).books);
  });

  it("does not cancel anything else", () => {
    const other = books.bankLines.find((line) => line.id !== open.id && line.id !== open.takesBack);
    expect(codeOf(books, matching(open, { kind: "cancel", lineId: other?.id ?? "" }))).toBe("invalid_input");
    expect(codeOf(books, matching(open, { kind: "cancel", lineId: open.id }))).toBe("invalid_input");
  });
});

describe("the sample bank", () => {
  it("differs from the ledger only by its unmatched lines", () => expectReconciled(sample));
  it("holds one line for each kind of question", () => {
    expect(unmatchedLines(sample).map((line) => [line.description, suggestMatch(sample, line)?.reason, suggestMatch(sample, line)?.isExact])).toEqual([
      ["TRANSFER REF 88213", undefined, undefined],
      ["ACH PARALLEL CAFE INV 1006 1009", "Pays invoices 1006 and 1009 in full", false],
      ["CARD PAYMENT HALCYON", "Invoice 1010, less a fee of 14.10", false],
      ["WIRE IN OAKLINE GROCERS INV 1008", "Pays invoice 1008, 87.20 short", false],
      ["MONTHLY SERVICE FEE", "The same as last time", false],
    ]);
  });
  it("agrees to the cent once every line is explained", () => {
    let books = sample;
    for (const line of unmatchedLines(sample)) books = must(books, matching(line, suggestMatch(books, line)?.match ?? { kind: "account", account: "4010" })).books;
    expect(books.bankBalance).toBe(cashBalance(books));
    expectReconciled(books);
  });
});

describe("a lump sum", () => {
  it("is split over the invoices it pays, and undone as a whole", () => {
    const { command, line } = suggested(sample, "PARALLEL");
    const { books, outcome } = must(sample, command);
    if (outcome.kind !== "bank") throw new Error(outcome.kind);
    expect(outcome.entries).toHaveLength(3);
    expect(combinedLines(outcome.entries)).toEqual([{ account: "1010", debit: 347544, credit: 0 }, { account: "1020", debit: 0, credit: 347544 }]);
    const parallel = books.invoices.filter((invoice) => invoice.customerId === "parallel" && invoice.state === "ISSUED");
    expect(parallel.map((invoice) => invoiceStatus(invoice, TODAY))).toEqual(["Paid", "Paid", "Paid"]);
    const undone = must(books, undoing(lineOf(books, "PARALLEL"))).books;
    expect(sumBy(undone.invoices, invoiceDue)).toBe(sumBy(sample.invoices, invoiceDue));
    expectReconciled(undone);
    expect(codeOf(undone, command)).toBe("stale");
    expect(codeOf(undone, matching({ ...line, revision: 3 }, suggestMatch(undone, line)?.match ?? { kind: "account", account: "4010" }))).toBe("ok");
  });

  it("must be used up exactly, and never pays more than is owed", () => {
    const line = lineOf(sample, "PARALLEL");
    const invoiceId = "inv-parallel-2026-12-03";
    expect(codeOf(sample, matching(line, { kind: "invoices", allocations: [{ invoiceId, amount: cents(100) }] }))).toBe("unbalanced");
    expect(codeOf(sample, matching(line, { kind: "invoices", allocations: [{ invoiceId, amount: line.amount }] }))).toBe("overpaid");
    const twice = { invoiceId, amount: cents(line.amount / 2) };
    expect(codeOf(sample, matching(line, { kind: "invoices", allocations: [twice, twice] }))).toBe("invalid_input");
  });
});

describe("a deposit that falls short", () => {
  it("leaves the rest of the invoice owed", () => {
    const { books } = must(sample, suggested(sample, "OAKLINE GROCERS INV").command);
    expect(sumBy(books.invoices.filter((invoice) => invoice.customerId === "oakline"), invoiceDue)).toBe(8720);
  });

  it("is a fee only when a person accepts it, and only up to 10%", () => {
    const { command, line, suggestion } = suggested(sample, "HALCYON");
    if (suggestion.match.kind !== "clearing") throw new Error(suggestion.match.kind);
    expect(codeOf(sample, matching(line, { ...suggestion.match, acceptFee: false }))).toBe("unbalanced");
    const { outcome } = must(sample, command);
    if (outcome.kind !== "bank") throw new Error(outcome.kind);
    expect(outcome.entries[0]?.lines.map((entry) => [entry.account, entry.debit, entry.credit])).toEqual([["1010", 47190, 0], ["5030", 1410, 0], ["1030", 0, 48600]]);
    const far = withLine(43739, "CARD PAYMENT HALCYON");
    expect(codeOf(far, matching(lineOf(far, "HALCYON"), suggestion.match))).toBe("unbalanced");
    const near = withLine(43740, "CARD PAYMENT HALCYON");
    expect(codeOf(near, matching(lineOf(near, "HALCYON"), suggestion.match))).toBe("ok");
  });
});

describe("money going out", () => {
  const uncashed = "payment-bill-SB-212";
  it("settles a bill payment by itself when the amount is exact", () => {
    const books = withLine(-95000, "CHECK 1182");
    expect(suggestMatch(books, lineOf(books, "CHECK"))).toMatchObject({ isExact: true, match: { itemIds: [uncashed] } });
  });
  it.each([-94000, -96000])("is refused when the bank took another amount: %i", (amount) => {
    const books = withLine(amount);
    expect(codeOf(books, matching(lineOf(books, "SOMETHING"), { kind: "clearing", itemIds: [uncashed], acceptFee: true }))).toBe("unbalanced");
  });
  it("cannot be explained by money coming in", () => {
    const books = withLine(-48600);
    const halcyon = waitingItems(books).find((item) => item.name === "Halcyon Offices")?.id ?? "";
    const line = lineOf(books, "SOMETHING");
    expect(codeOf(books, matching(line, { kind: "clearing", itemIds: [halcyon], acceptFee: false }))).toBe("invalid_input");
    expect(codeOf(books, matching(line, { kind: "invoices", allocations: [] }))).toBe("invalid_input");
  });
});

describe("a match", () => {
  const fee = () => lineOf(sample, "SERVICE FEE");
  it("never touches a control account directly", () => {
    for (const account of ["1010", "1020", "1030", "2010", "2020"] as const) expect(codeOf(sample, matching(fee(), { kind: "account", account }))).toBe("invalid_input");
  });
  it("cannot be made twice, and carries today's date when the month of the line is locked", () => {
    const { books } = must(sample, matching(fee(), { kind: "account", account: "5100" }));
    expect(codeOf(books, matching(lineOf(books, "SERVICE FEE"), { kind: "account", account: "5100" }))).toBe("already_decided");
    const late = withLine(-100, "OLD", "2026-11-30");
    const { outcome } = must(late, matching(lineOf(late, "OLD"), { kind: "account", account: "5100" }));
    expect(outcome.kind === "bank" && outcome.entries.map((entry) => entry.postingDate)).toEqual(["2026-12-24"]);
  });
  it("two equal payments are never settled without a person", () => {
    const batch = sample.cardBatches[0];
    if (!batch) throw new Error("No batch");
    const { bankLineId: _settled, ...open } = batch;
    const books: Books = { ...withLine(batch.amount - batch.fee, "CARD PROCESSOR PAYOUT"), cardBatches: [{ ...open, id: "a" }, { ...open, id: "b" }] };
    expect(suggestMatch(books, lineOf(books, "CARD PROCESSOR"))?.isExact).toBe(false);
  });
});

describe("any sequence of matches", () => {
  const step = fc.record({
    action: fc.constantFrom("suggested", "account", "clearing", "invoices", "undo", "pay", "take_back", "write_off"),
    line: fc.nat(), pick: fc.nat(), amount: fc.integer({ min: 1, max: 500_000 }), fee: fc.boolean(),
  });

  it("keeps bank, ledger, clearing and invoices in agreement", () => {
    const recent = sample.bankLines.slice(-9).map((line) => line.id);
    let matches = 0;
    let undos = 0;
    fc.assert(
      fc.property(fc.array(step, { minLength: 10, maxLength: 30 }), (steps) => {
        let books = sample;
        for (const { action, line: at, pick, amount, fee } of steps) {
          const line = findById(books.bankLines, recent[at % recent.length] ?? "");
          const invoice = books.invoices[pick % books.invoices.length];
          const item = waitingItems(books)[pick % Math.max(1, waitingItems(books).length)];
          if (!line || !invoice) throw new Error("The sample books are empty");
          const on = { invoiceId: invoice.id, revision: invoice.revision };
          const command: Command =
            action === "undo" ? undoing(line)
            : action === "pay" ? { type: "record_payment", ...on, amount: cents(amount), on: TODAY }
            : action === "take_back" ? { type: "reverse_payment", ...on, paymentId: invoice.payments.at(-1)?.id ?? "" }
            : action === "write_off" ? { type: "write_off_invoice", ...on }
            : matching(line,
                action === "account" ? { kind: "account", account: "5100" }
                : action === "clearing" ? { kind: "clearing", itemIds: item ? [item.id] : [], acceptFee: fee }
                : action === "invoices" ? { kind: "invoices", allocations: [{ invoiceId: invoice.id, amount: line.amount }] }
                : (suggestMatch(books, line)?.match ?? { kind: "account", account: "4010" }));
          const result = run(books, command);
          if (!result.ok) continue;
          if (command.type === "match_bank_line") matches++;
          if (command.type === "unmatch_bank_line") undos++;
          expect(result.value.books.journal.slice(0, books.journal.length)).toEqual(books.journal);
          books = result.value.books;
        }
        expectReconciled(books);
      }),
      { numRuns: 200 },
    );
    // The property means nothing if every command was refused.
    expect(matches).toBeGreaterThan(200);
    expect(undos).toBeGreaterThan(100);
  });
});
