import { describe, expect, it } from "vitest";
import { sampleBooks } from "@/data/seed";
import { serviceBooks } from "@/data/service-books";
import { TODAY } from "@/data/clock";
import type { Books } from "./books";
import { disagreements, monthToClose, openWork } from "./closing";
import { applyCommand } from "./commands";
import { cents } from "./money";

const sample = sampleBooks();
const december = { type: "lock_month", start: "2026-12-01" } as const;
const january = "2027-01-04T09:00:00Z";
const lock = (books: Books, now = january, actorId = "elena") => applyCommand(books, december, { actorId, now });
const refusal = (result: ReturnType<typeof lock>) => (result.ok ? "done" : `${result.error.code}: ${result.error.message}`);

describe("closing a month", () => {
  it("lists what is left to do in the sample's December", () => {
    const month = monthToClose(sample.periods);
    expect(month?.start).toBe("2026-12-01");
    if (!month) return;
    const work = openWork(sample, month, TODAY);
    expect(work.missingBills.map((vendor) => vendor.name)).toEqual(["Harbor Point Properties"]);
    expect(work.slowPayments.map((item) => item.detail)).toEqual(["Bill SB-212"]);
    expect([work.bills.length, work.drafts.length, work.bankLines.length]).toEqual([10, 2, 5]);
  });

  it("names money at a service that is in no account, up to the end of the month", () => {
    const [november, all] = (["2026-11-30", "2026-12-31"] as const).map((end) => openWork(serviceBooks(), { start: "2026-11-01", end, status: "OPEN" }, TODAY).unexplained.length);
    expect([november, all]).toEqual([1, 11]);
  });

  it("locks a month that is over, and nothing can be posted in it afterwards", () => {
    const locked = lock(sample);
    expect(locked.ok).toBe(true);
    if (!locked.ok) return;
    const { books } = locked.value;
    expect(books.periods.map((period) => period.status)).toEqual(["LOCKED", "LOCKED", "LOCKED", "LOCKED"]);
    expect(refusal(applyCommand(books, { type: "approve", proposalId: "p-northline", revision: 1 }, { actorId: "elena", now: january }))).toContain("period_closed");
    expect(refusal(lock(books))).toBe("already_decided: December 2026 is already locked.");
  });

  it("is for owners, in order, and only once the month is over", () => {
    expect(refusal(lock(sample, january, "tom"))).toBe("not_allowed: Only an owner can lock a month.");
    expect(refusal(lock(sample, "2026-12-31T23:59:59Z"))).toBe("wrong_state: December 2026 is not over yet.");
    const reopened: Books = { ...sample, periods: sample.periods.map((period) => ({ ...period, status: "OPEN" })) };
    expect(refusal(lock(reopened))).toBe("wrong_state: Lock September 2026 first.");
  });

  it("is refused while the ledger and the documents disagree", () => {
    expect(disagreements(sample)).toEqual([]);
    const [first, ...rest] = sample.bills.toReversed();
    if (!first) throw new Error("The sample has no bills");
    const wrong: Books = { ...sample, bills: [...rest, { ...first, amount: cents(first.amount + 100) }] };
    expect(disagreements(wrong).map(({ account }) => account)).toEqual(["Accounts Payable"]);
    expect(refusal(lock(wrong))).toContain("books_disagree");
  });
});
