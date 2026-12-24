import { describe, expect, it } from "vitest";
import { readSpan } from "@/ledger/spans";
import { totalsOf } from "@/ledger/statements";
import { activityOf } from "@/ledger/activity";
import { type Books, GROWING, type Slice } from "@/ledger/books";
import { applyCommand } from "@/ledger/commands";
import { type History, pageOf } from "@/ledger/history";
import { suggestMatch } from "@/ledger/matching";
import { assess } from "@/ledger/policy";
import { searchBooks } from "@/ledger/search";
import { closureOf, workingSet } from "@/ledger/working-set";
import { NOW, TODAY } from "./clock";
import { callFor, pathOf, pathTo } from "./http-client";
import { sampleBooks } from "./seed";
import { Walker } from "./walker";

/**
 * The server has the same rules, written in Crystal. These files hold it to them: the sample company it hands out, and
 * walks through it with what this side answered at each step. `npx vitest run -u` writes them after a rule changes, and
 * the server's specs then fail until it follows.
 */
const SAMPLE = "../../server/src/db/sample_books.json";
const WALKS = "../../server/spec/fixtures/walks.json";

const WALK_COUNT = 18;
const STEPS = 60;
const JUDGE_EVERY = 10;

/** Only what differs from the start, so the file stays small enough to read. */
function changes(from: Books, to: Books) {
  const before = new Map<string, string>();
  for (const list of LISTS) for (const item of from[list]) before.set(`${list}/${item.id}`, JSON.stringify(item));
  const policy = JSON.stringify(from.policy) === JSON.stringify(to.policy) ? {} : { policy: to.policy };
  const letterhead = JSON.stringify(from.letterhead) === JSON.stringify(to.letterhead) ? {} : { letterhead: to.letterhead };
  // Only a payment to a vendor that was taken back ever leaves.
  const kept = new Set(to.billPayments.map(({ id }) => id));
  const gone = from.billPayments.map(({ id }) => id).filter((id) => !kept.has(id));
  const { balances, lastEntry, lastInvoice, bankBalance } = to;
  return { ...policy, ...letterhead, ...(gone.length > 0 ? { gone } : {}), balances, lastEntry, lastInvoice, bankBalance, ...Object.fromEntries(LISTS.map((list) => [list, to[list].filter((item) => before.get(`${list}/${item.id}`) !== JSON.stringify(item))])) };
}
const LISTS = ["vendors", "journal", "bills", "proposals", "invoices", "bankLines", "cardBatches", "billPayments", "customers"] as const;

/** What may happen by itself: how each bill is judged, and which bank lines have one exact answer. */
function judge(books: Books) {
  return {
    proposals: books.proposals.map((proposal) => {
      const { tier, confidence, approvalsRequired, secondPerson, stops, doubts, signals } = assess(books, proposal);
      return { id: proposal.id, tier, confidence, approvalsRequired, secondPerson, doubts: doubts.map(({ kind }) => kind), stops: stops.map(({ kind }) => kind), passed: signals.filter(({ passed }) => passed).map(({ id }) => id) };
    }),
    bankLines: books.bankLines.map((line) => {
      const suggestion = suggestMatch(books, line);
      return { id: line.id, ...(suggestion?.isExact && suggestion.match.kind === "clearing" ? { exact: suggestion.match.itemIds[0] } : {}) };
    }),
  };
}

/** Which rows of each list were sent. Their contents are compared at the end of the walk. */
const idsIn = (slice: Slice) => Object.fromEntries(GROWING.map((list) => [list, slice[list].map(({ id }) => id)]));

const HISTORIES: readonly History[] = [
  { list: "entries" }, { list: "entries", account: "1010" }, { list: "bills", show: "all" }, { list: "bills", show: "paid" }, { list: "invoices" }, { list: "bankLines" },
];
const SPANS = ["2026-09", "2026-12", "2026-Q4", "2026", "2027", "2026-10-10_2026-11-17"].flatMap((key) => readSpan(key) ?? []);
const SEARCHES = ["a", "INV", "10", " northline ", "card", "18.00", "draft invoice", "reversal of", "%", "gas_", "1,2"];

/** What can be read of the books besides the part that matters now. */
function reading(books: Books) {
  const lists = ["journal", "bills", "invoices", "bankLines", "proposals"] as const;
  return {
    pages: HISTORIES.map((history) => {
      const pages: object[] = [];
      let next: string | undefined;
      do {
        const page = pageOf(books, history, next);
        if (!page.ok) throw new Error(page.error.message);
        next = page.value.next;
        pages.push({ rows: idsIn(page.value.rows), ...(next ? { next } : {}) });
      } while (next);
      return { path: pathOf(history), pages };
    }),
    opened: lists.flatMap((list) =>
      books[list].filter((_, index) => index % 9 === 4).map(({ id }) => ({ path: pathTo({ list, id }), rows: idsIn(closureOf(books, { [list]: [id] })) })),
    ),
    activity: activityOf(books.journal, TODAY),
    totals: SPANS.map(({ from, to }) => totalsOf(books.journal, from, to)),
    searches: SEARCHES.map((text) => ({ text, rows: idsIn(searchBooks(books, text)) })),
  };
}

function walk(seed: number) {
  const start = sampleBooks();
  const walker = new Walker(seed);
  let books = start;
  const steps = Array.from({ length: STEPS }, (_, index) => {
    const actor = walker.actor();
    const command = walker.next(books);
    const applied = applyCommand(books, command, { actorId: actor, now: NOW });
    if (applied.ok) books = applied.value.books;
    const judged = index % JUDGE_EVERY === 0 ? { judged: { ...judge(books), part: idsIn(workingSet(books, NOW)) } } : {};
    return { actor, type: command.type, ...callFor(command), ...(applied.ok ? { outcome: applied.value.outcome } : { error: applied.error }), ...judged };
  });
  return { seed, steps, changes: changes(start, books), reading: reading(books) };
}

describe("what the server is held to", () => {
  it("the sample company", async () => {
    await expect(`${JSON.stringify(sampleBooks(), null, 1)}\n`).toMatchFileSnapshot(SAMPLE);
  });

  it("walks that reach every command, done and refused", async () => {
    const walks = Array.from({ length: WALK_COUNT }, (_, index) => walk(index + 1));
    const steps = walks.flatMap((each) => each.steps);
    const reached = (did: boolean) => new Set(steps.filter((step) => "outcome" in step === did).map((step) => step.type));
    expect([...reached(true)].sort()).toEqual([
      "add_customer", "approve", "change_customer", "change_letterhead", "change_policy", "credit_invoice", "finalize_invoice", "match_bank_line", "record_bill_payment", "record_payment", "reject", "reverse", "reverse_bill_payment", "reverse_payment",
      "save_invoice", "undo", "unmatch_bank_line", "void_invoice", "write_off_invoice",
    ]);
    const codes = new Set(steps.flatMap((step) => ("error" in step ? [step.error.code] : [])));
    expect([...codes].sort()).toEqual([
      "already_decided", "bank_unverified", "duplicate_bill", "invalid_input", "not_allowed", "not_found", "not_reversible", "overpaid", "period_closed",
      "same_approver", "stale", "unbalanced", "wrong_state",
    ]);
    const judged = steps.flatMap((step) => ("judged" in step && step.judged ? [step.judged] : []));
    expect(new Set(judged.flatMap(({ proposals }) => proposals.map(({ tier }) => tier)))).toEqual(new Set([1, 2, 3]));
    expect(new Set(judged.flatMap(({ proposals }) => proposals.map(({ secondPerson }) => secondPerson)))).toEqual(new Set([null, "amount", "bank", "own"]));
    expect(new Set(judged.flatMap(({ proposals }) => proposals.flatMap(({ doubts }) => doubts)))).toEqual(new Set(["no_account"]));
    expect(judged.some(({ bankLines }) => bankLines.some((line) => "exact" in line))).toBe(true);
    await expect(`${JSON.stringify({ walks })}\n`).toMatchFileSnapshot(WALKS);
  });
});
