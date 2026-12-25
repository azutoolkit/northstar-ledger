import { describe, expect, it } from "vitest";
import { NOW, TODAY } from "@/data/clock";
import { sampleBooks } from "@/data/seed";
import { serviceBooks } from "@/data/service-books";
import { ServiceWalker } from "@/data/service-walker";
import { Walker } from "@/data/walker";
import { cashBalance, unmatchedLines, waitingItems } from "./bank";
import { type Books, GROWING, findById } from "./books";
import { disagreements, monthToClose, openWork } from "./closing";
import { type Command, applyCommand, subjectOf } from "./commands";
import { type History, PAGE_SIZE, pageOf, rowsOf } from "./history";
import { suggestMatch } from "./matching";
import { RECENT_BILLS, assess, duplicateOf } from "./policy";
import { closureOf, withMore, workingSet } from "./working-set";

const SEEDS = Array.from({ length: 12 }, (_, index) => index + 101);
const STEPS = 80;
/** From here on, the company is paid online. */
const ONLINE = 200;
const ALL_SEEDS = [...SEEDS, ...SEEDS.map((seed) => seed + ONLINE)];

/** Books that commands were let loose on, with the command that came next. */
function* walk(seed: number, steps = STEPS): Generator<{ readonly books: Books; readonly command: Command; readonly actorId: string }> {
  const walker = seed > ONLINE ? new ServiceWalker(seed) : new Walker(seed);
  let books = seed > ONLINE ? serviceBooks() : sampleBooks();
  for (let step = 0; step < steps; step += 1) {
    const actorId = walker.actor();
    const command = walker.next(books);
    yield { books, command, actorId };
    const applied = applyCommand(books, command, { actorId, now: NOW });
    if (applied.ok) books = applied.value.books;
  }
}

/** Everything a screen or a rule reads about work that is open. */
function answers(books: Books) {
  const pending = books.proposals.filter((proposal) => proposal.status === "PENDING");
  const closing = monthToClose(books.periods);
  return {
    assessed: pending.map((proposal) => assess(books, proposal)),
    suggested: unmatchedLines(books).map((line) => [line.id, suggestMatch(books, line)]),
    waiting: waitingItems(books).map((item) => item.id),
    disagreements: disagreements(books),
    openWork: closing && openWork(books, closing, TODAY),
    totals: [books.bankBalance, cashBalance(books), books.lastEntry, books.lastInvoice],
  };
}

describe("the part of the books that matters now", () => {
  it.each(ALL_SEEDS)("answers everything as the whole does, walk %i", (seed) => {
    for (const { books } of walk(seed)) expect(answers(workingSet(books, NOW))).toEqual(answers(books));
  });

  it.each(ALL_SEEDS)("with one document opened, does what the whole does, walk %i", (seed) => {
    for (const { books, command, actorId } of walk(seed)) {
      const subject = subjectOf(command);
      const part = withMore(workingSet(books, NOW), subject ? [closureOf(books, { [subject.list]: [subject.id] })] : []);
      const [there, here] = [books, part].map((from) => applyCommand(from, command, { actorId, now: NOW }));
      if (!there?.ok || !here?.ok) {
        // Something that is in no list cannot be found, however it would have been refused.
        if (there && !there.ok && here && !here.ok && here.error.code === "not_found") continue;
        expect(here).toEqual(there);
        continue;
      }
      expect(here.value.outcome).toEqual(there.value.outcome);
      expect(here.value.books.balances).toEqual(there.value.books.balances);
    }
  });

  it("finds a bill sent twice, however long ago the first one was", () => {
    const sample = sampleBooks();
    const stopped = sample.proposals.find((proposal) => assess(sample, proposal).stops.some((stop) => stop.kind === "duplicate"));
    const first = stopped && duplicateOf(sample, stopped);
    if (!stopped || !first) throw new Error("The sample has no duplicate");
    const later = Array.from({ length: RECENT_BILLS + 1 }, (_, index) => ({ ...first, id: `later-${index}`, number: `later-${index}`, billDate: TODAY, paid: first.amount }));
    const books = { ...sample, bills: [{ ...first, paid: first.amount }, ...sample.bills.filter((bill) => bill !== first), ...later] };
    expect(assess(workingSet(books, NOW), stopped)).toEqual(assess(books, stopped));
    expect(assess(books, stopped).stops.map((stop) => stop.kind)).toContain("duplicate");
  });

  it("is a part: nothing in it is made up, and history is left out", () => {
    const books = sampleBooks();
    const part = workingSet(books, NOW);
    for (const list of GROWING) for (const { id } of part[list]) expect(findById<{ readonly id: string }>(books[list], id)).toBeDefined();
    expect(part.journal.length).toBeLessThan(books.journal.length);
    expect(part.bankLines.length).toBeLessThan(books.bankLines.length);
  });
});

const HISTORIES: readonly History[] = [
  { list: "entries" }, { list: "entries", account: "1010" }, { list: "bills", show: "all" }, { list: "bills", show: "paid" }, { list: "invoices" }, { list: "bankLines" },
  { list: "bills", show: "all", vendorId: "brightline" }, { list: "bills", show: "paid", vendorId: "brightline" }, { list: "vendorCredits", vendorId: "tidewater" }, { list: "invoices", customerId: "parallel" },
];

describe("history", () => {
  const page = (books: Books, history: History, after?: string) => {
    const result = pageOf(books, history, after);
    if (!result.ok) throw new Error(result.error.message);
    return result.value;
  };

  it.each(HISTORIES)("shows every row once, page after page: %o", (history) => {
    const books = sampleBooks();
    let shown = workingSet(books, NOW);
    let next: string | undefined;
    do {
      const { rows, next: following } = page(books, history, next);
      shown = withMore(shown, [rows]);
      next = following;
      const seen = rowsOf(shown, history, next).map((row) => row.id);
      expect(seen).toEqual(rowsOf(books, history).slice(0, seen.length).map((row) => row.id));
      if (next) expect(seen.length % PAGE_SIZE).toBe(0);
    } while (next);
    expect(rowsOf(shown, history)).toHaveLength(rowsOf(books, history).length);
  });

  it("neither skips nor repeats while entries are being posted", () => {
    const steps = [...walk(7, 60)];
    const [first, last] = [steps[0]?.books, steps.at(-1)?.books];
    if (!first || !last) throw new Error("The walk is empty");
    const one = page(first, { list: "entries" });
    const two = page(last, { list: "entries" }, one.next);
    const before = rowsOf(first, { list: "entries" }).slice(0, PAGE_SIZE).map((entry) => entry.id);
    const after = rowsOf(last, { list: "entries" }).map((entry) => entry.id);
    const start = after.indexOf(before.at(-1) ?? "") + 1;
    for (const id of after.slice(start, start + PAGE_SIZE)) expect(findById(two.rows.journal, id)).toBeDefined();
    expect(after.slice(start).filter((id) => before.includes(id))).toEqual([]);
  });

  it("refuses a place that is none", () => {
    for (const after of ["", "x", "2026-12-01", "2026-13-01~1~x", "2026-12-01~-1~x"]) expect(pageOf(sampleBooks(), { list: "entries" }, after).ok).toBe(false);
  });
});
