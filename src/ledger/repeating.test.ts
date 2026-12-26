import { describe, expect, it } from "vitest";
import { NOW } from "@/data/clock";
import { sampleBooks } from "@/data/seed";
import type { AccountCode } from "./accounts";
import type { Books } from "./books";
import type { IsoDate } from "./calendar";
import { type Command, applyCommand } from "./commands";
import { cents } from "./money";
import { type RepeatingTerms, daysAhead, nextDay } from "./repeating";

const act = (books: Books, command: Command, actorId = "elena", now = NOW) => applyCommand(books, command, { actorId, now });
function done(books: Books, command: Command, actorId?: string, now?: string): Books {
  const result = act(books, command, actorId, now);
  if (!result.ok) throw new Error(result.error.message);
  return result.value.books;
}
function refused(books: Books, command: Command, actorId?: string): string {
  const result = act(books, command, actorId);
  return result.ok ? "" : result.error.message;
}

const TERMS: RepeatingTerms = {
  customerId: "oakline", items: [{ description: " Weekly beans ", quantity: 2, unitPrice: cents(100_00), account: "4010" }], taxBps: 800, every: "MONTH", firstDay: "2026-12-31", sends: false,
};
const saving = (changes: Partial<RepeatingTerms> = {}, revision = 0) => ({ type: "save_repeating", repeatingId: "rep-1", revision, terms: { ...TERMS, ...changes } }) as const satisfies Command;
const on = (type: "pause_repeating" | "resume_repeating" | "stop_repeating", revision: number) => ({ type, repeatingId: "rep-1", revision }) as const satisfies Command;
const reachable = (books: Books): Books => ({ ...books, customers: books.customers.map((customer) => ({ ...customer, email: "pay@customer.example" })) });
const only = (books: Books) => books.repeating.find(({ id }) => id === "rep-1");

describe("the days of a repeating invoice", () => {
  const days = (every: RepeatingTerms["every"], firstDay: IsoDate, from = firstDay, most = 4) => daysAhead({ every, firstDay }, from, most);

  it("fall on the last day of a shorter month, and on the 31st again after it", () => {
    expect(days("MONTH", "2027-01-31")).toEqual(["2027-01-31", "2027-02-28", "2027-03-31", "2027-04-30"]);
    expect(days("MONTH", "2028-01-30")).toEqual(["2028-01-30", "2028-02-29", "2028-03-30", "2028-04-30"]);
    expect(days("QUARTER", "2026-11-30")).toEqual(["2026-11-30", "2027-02-28", "2027-05-30", "2027-08-30"]);
  });

  it("go over the end of a year, and keep a leap day", () => {
    expect(days("WEEK", "2026-12-24")).toEqual(["2026-12-24", "2026-12-31", "2027-01-07", "2027-01-14"]);
    expect(days("YEAR", "2028-02-29", "2028-02-29", 5)).toEqual(["2028-02-29", "2029-02-28", "2030-02-28", "2031-02-28", "2032-02-29"]);
  });

  it("are found from any day, in steps of one as well as at once", () => {
    for (const every of ["WEEK", "MONTH", "QUARTER", "YEAR"] as const) {
      for (const firstDay of ["2026-01-31", "2028-02-29", "2026-12-24"] as const) {
        for (const day of daysAhead({ every, firstDay }, firstDay, 60)) expect(nextDay({ every, firstDay }, day)).toBe(day);
      }
    }
    expect(nextDay({ every: "MONTH", firstDay: "2026-01-31" }, "2026-03-01")).toBe("2026-03-31");
  });

  it("end with the last one", () => {
    expect(daysAhead({ every: "MONTH", firstDay: "2026-12-31", lastDay: "2027-02-28" }, "2026-12-24", 9)).toEqual(["2026-12-31", "2027-01-31", "2027-02-28"]);
    expect(nextDay({ every: "MONTH", firstDay: "2026-12-31", lastDay: "2027-02-27" }, "2027-02-01")).toBeUndefined();
  });
});

describe("repeating invoices", () => {
  it("post nothing when they are set up", () => {
    const before = sampleBooks();
    const books = done(before, saving());
    expect(only(books)).toEqual({ ...TERMS, items: [{ description: "Weekly beans", quantity: 2, unitPrice: 100_00 }], id: "rep-1", nextOn: "2026-12-31", paused: false, stopped: false, preparedBy: "elena", revision: 1 });
    expect([books.invoices, books.journal]).toEqual([before.invoices, before.journal]);
  });

  it("start today or later, and end after that", () => {
    const books = sampleBooks();
    expect(refused(books, saving({ firstDay: "2026-12-23" }))).toBe("The first day has passed.");
    expect(refused(books, saving({ firstDay: "2126-12-23" }))).toBe("The first day is too far ahead.");
    expect(refused(books, saving({ lastDay: "2026-12-30" }))).toBe("The last day is before the first.");
    expect(only(done(books, saving({ firstDay: "2026-12-24" })))?.nextOn).toBe("2026-12-24");
  });

  it("send by themselves only where that can work and is allowed", () => {
    const books = sampleBooks();
    expect(refused(books, saving({ sends: true }))).toBe("This customer has no email address, so nothing can be sent.");
    const large = saving({ sends: true, items: [{ description: "Roaster", quantity: 1, unitPrice: cents(90_000_00) }] });
    expect(refused(reachable(books), large, "tom")).toMatch(/^Above .+, only an owner may do this\.$/);
    expect(only(done(reachable(books), large))?.sends).toBe(true);
    const small = done(reachable(books), saving({ sends: true }), "tom");
    expect(only(small)?.preparedBy).toBe("tom");
    expect(only(small)?.sendsTo).toBeTruthy();
    expect(only(done(small, saving({ sends: false }, 1)))).not.toHaveProperty("sendsTo");
  });

  it("do not bill the days they were paused", () => {
    const paused = done(done(sampleBooks(), saving({ every: "WEEK", firstDay: "2026-12-24" })), on("pause_repeating", 1));
    expect(only(paused)).not.toHaveProperty("nextOn");
    expect(refused(paused, on("pause_repeating", 2))).toBe("This repeating invoice is not active.");
    expect(only(done(paused, on("resume_repeating", 2)))?.nextOn).toBe("2026-12-24");
    expect(only(done(paused, on("resume_repeating", 2), "elena", "2027-01-15T09:00:00Z"))?.nextOn).toBe("2027-01-21");
  });

  it("are resumed above the limit by an owner only", () => {
    const large = saving({ sends: true, items: [{ description: "Roaster", quantity: 1, unitPrice: cents(90_000_00) }] });
    const paused = done(done(reachable(sampleBooks()), large), on("pause_repeating", 1), "tom");
    expect(refused(paused, on("resume_repeating", 2), "tom")).toMatch(/only an owner/);
    expect(only(done(paused, on("resume_repeating", 2)))?.nextOn).toBe("2026-12-31");
  });

  it("keep a day that is due when something else changes, and never bill one twice", () => {
    const start = done(sampleBooks(), saving({ firstDay: "2026-12-24" }));
    // The server was down on the 24th, and somebody changes it on the 26th.
    const later = done(start, saving({ firstDay: "2026-12-24", taxBps: 0 }, 1), "elena", "2026-12-26T09:00:00Z");
    expect(only(later)?.nextOn).toBe("2026-12-24");
    const billed: Books = { ...start, repeating: start.repeating.map((one) => ({ ...one, billedOn: "2026-12-24" as const, nextOn: "2027-01-24" as const })) };
    expect(only(done(billed, saving({ firstDay: "2026-12-24", every: "WEEK" }, 1)))?.nextOn).toBe("2026-12-31");
  });

  it("need a day that is still to come", () => {
    const books = done(sampleBooks(), saving({ firstDay: "2026-12-24", lastDay: "2027-12-24" }));
    const change = (lastDay: IsoDate) => act(books, saving({ every: "WEEK", firstDay: "2026-12-24", lastDay }, 1), "elena", "2027-02-05T09:00:00Z");
    expect(change("2027-02-10")).toMatchObject({ ok: false, error: { message: "No day is left before the last one." } });
    expect(change("2027-02-11").ok).toBe(true);
  });

  it("stay stopped", () => {
    const books = done(done(sampleBooks(), saving()), on("stop_repeating", 1));
    expect(only(books)).toMatchObject({ stopped: true, revision: 2 });
    expect(refused(books, saving({}, 2))).toBe("This repeating invoice was stopped.");
    expect(refused(books, on("resume_repeating", 1))).toBe("This repeating invoice changed while you were looking. Review it again.");
  });

  it("keep an account of the company from being removed", () => {
    const added = done(sampleBooks(), { type: "add_account", code: "4030", name: "Repairs" });
    const books = done(added, saving({ items: [{ description: "Service", quantity: 1, unitPrice: cents(50_00), account: "4030" as AccountCode }] }));
    expect(refused(books, { type: "remove_account", code: "4030" as AccountCode })).toBe("These books name Repairs already, so it can only be retired.");
  });
});
