import { describe, expect, it } from "vitest";
import { sampleBooks } from "@/data/seed";
import { NOW } from "@/data/clock";
import { serviceBooks } from "@/data/service-books";
import type { Books } from "./books";
import { type Command, applyCommand } from "./commands";
import { openRequests, requestDue } from "./deposit-requests";
import { cents } from "./money";

const act = (books: Books, command: Command, actorId = "elena") => applyCommand(books, command, { actorId, now: NOW });
function done(books: Books, command: Command): Books {
  const result = act(books, command);
  if (!result.ok) throw new Error(result.error.message);
  return result.value.books;
}
function refused(books: Books, command: Command): string {
  const result = act(books, command);
  return result.ok ? "" : result.error.message;
}

const ASK = { type: "request_deposit", requestId: "ask-1", customerId: "oakline", amount: cents(500_00), description: " Roaster,  half ahead ", dueDate: "2027-01-15" } as const satisfies Command;
const line = { id: "bank-ahead", on: "2026-12-22", amount: cents(500_00), description: "OAKLINE", revision: 1 } as const;
const paidAtBank = { type: "match_bank_line", lineId: line.id, revision: 1, match: { kind: "invoices", allocations: [], deposit: { customerId: "oakline", amount: cents(500_00), requestId: "ask-1" } } } as const satisfies Command;

describe("deposit requests", () => {
  it("get numbers of their own and post nothing", () => {
    const before = sampleBooks();
    const books = done(done(before, ASK), { ...ASK, requestId: "ask-2" });
    expect(books.depositRequests.map(({ number, on, description }) => [number, on, description])).toEqual([
      [101, "2026-12-24", "Roaster, half ahead"], [102, "2026-12-24", "Roaster, half ahead"],
    ]);
    expect([books.lastInvoice, books.lastEntry, books.balances]).toEqual([before.lastInvoice, before.lastEntry, before.balances]);
  });

  it("are paid by a deposit at the bank, and open again without it", () => {
    const start = sampleBooks();
    const asked = done({ ...start, bankLines: [...start.bankLines, line], bankBalance: cents(start.bankBalance + line.amount) }, ASK);
    const paid = done(asked, paidAtBank);
    expect(paid.depositRequests).toMatchObject([{ depositId: "deposit-bank-ahead-r1", revision: 2 }]);
    expect(refused(paid, { type: "withdraw_deposit_request", requestId: "ask-1", revision: 2 })).toBe("This deposit request is not open.");
    const back = done(paid, { type: "unmatch_bank_line", lineId: line.id, revision: 2 });
    expect(openRequests(back).map(requestDue)).toEqual([500_00]);
    expect(back.depositRequests[0]).not.toHaveProperty("depositId");
  });

  it("are paid in whole or stay open", () => {
    const start = sampleBooks();
    const books = done({ ...start, bankLines: [...start.bankLines, { ...line, amount: cents(400_00) }] }, ASK);
    const less = { ...paidAtBank, match: { ...paidAtBank.match, deposit: { ...paidAtBank.match.deposit, amount: cents(400_00) } } };
    expect(refused(books, less)).toBe("This request is for 500.00. Keep the money without it, then withdraw the request.");
  });

  it("are not paid by money that comes after they were withdrawn", () => {
    const start = sampleBooks();
    const books = done(done({ ...start, bankLines: [...start.bankLines, line] }, ASK), { type: "withdraw_deposit_request", requestId: "ask-1", revision: 1 });
    expect(refused(books, paidAtBank)).toBe("This deposit request is not open.");
  });

  it("let a second payment be kept for the customer, and given back", () => {
    const start = serviceBooks();
    const kept = done(start, { type: "post_movement", movementId: "mv-asked-twice", revision: 1, how: { kind: "deposit", customerId: "parallel" } });
    // The first payment still pays the request, and the refund now gives the second deposit back.
    expect(kept.depositRequests.find(({ id }) => id === "ask-paid")?.depositId).toBe("deposit-mv-asked-r1");
    const given = done(kept, { type: "post_movement", movementId: "mv-asked-back", revision: 1, how: { kind: "deposit" } });
    expect(given.deposits.find(({ movementId }) => movementId === "mv-asked-twice")?.refunds).toMatchObject([{ amount: 150_00 }]);
    expect(refused(given, { type: "reopen_movement", movementId: "mv-asked-twice", revision: 2 })).toBe("Some of this deposit was paid back. Take that back first.");
    const undone = done(kept, { type: "reopen_movement", movementId: "mv-asked-twice", revision: 2 });
    expect(undone.movements.find(({ id }) => id === "mv-asked-back")).not.toHaveProperty("depositId");
  });

  it("are paid by money at a service that was meant for them", () => {
    const books = done(serviceBooks(), { type: "post_movement", movementId: "mv-asked-open", revision: 1, how: { kind: "deposit", customerId: "oakline" } });
    expect(books.depositRequests.find(({ id }) => id === "ask-open")?.depositId).toBe("deposit-mv-asked-open-r1");
  });
});
