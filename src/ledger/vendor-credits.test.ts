import { describe, expect, it } from "vitest";
import { NOW, TODAY } from "@/data/clock";
import { sampleBooks } from "@/data/seed";
import { type Books, amountDue, findById } from "./books";
import { disagreements } from "./closing";
import { type Command, applyCommand } from "./commands";
import { cashAhead } from "./forecast";
import { suggestMatch } from "./matching";
import { type Cents, cents } from "./money";
import { assess, creditsLikeTyped } from "./policy";
import { creditLeft } from "./vendor-credits";

const sample = sampleBooks();
const run = (books: Books, command: Command, actorId = "elena") => applyCommand(books, command, { actorId, now: NOW });
const must = (books: Books, command: Command, actorId = "elena") => {
  const result = run(books, command, actorId);
  if (!result.ok) throw new Error(`${result.error.code}: ${result.error.message}`);
  expect(disagreements(result.value.books)).toEqual([]);
  return result.value;
};
const told = (books: Books, command: Command, actorId = "elena"): string => {
  const result = run(books, command, actorId);
  return result.ok ? "done" : result.error.message;
};
const theCredit = (books: Books, id = "vc-tidewater") => {
  const credit = findById(books.vendorCredits, id);
  if (!credit) throw new Error(id);
  return credit;
};
const owed = (vendorId: string) => {
  const bill = sample.bills.find((one) => one.vendorId === vendorId && amountDue(one) > 0);
  if (!bill) throw new Error(vendorId);
  return bill;
};
const bill = owed("tidewater");
const billIn = (books: Books) => findById(books.bills, bill.id);
const use = (books: Books, amount: number, billId = bill.id): Command => ({ type: "use_vendor_credit", creditId: "vc-tidewater", revision: theCredit(books).revision, billId, amount: cents(amount) });
const typed = (more: Partial<Extract<Command, { type: "record_vendor_credit" }>> = {}): Command => ({
  type: "record_vendor_credit", creditId: "vc-1", vendorId: "loom", number: "C-1", on: TODAY, amount: cents(5000), account: "5010", reason: "Billed twice", ...more,
});

describe("a typed credit", () => {
  it("takes the amount off what is owed and off its account", () => {
    const { books, outcome } = must(sample, typed());
    expect(outcome.kind === "vendor_credit" && outcome.entry?.lines).toEqual([
      { account: "2010", debit: 5000, credit: 0 },
      { account: "5010", debit: 0, credit: 5000 },
    ]);
    expect(creditLeft(theCredit(books, "vc-1"))).toBe(5000);
  });

  it("has to make sense", () => {
    expect(told(sample, typed({ vendorId: "nobody" }))).toBe("This vendor does not exist.");
    expect(told(sample, typed({ number: " " }))).toBe("Enter the credit's number, up to 60 characters.");
    expect(told(sample, typed({ reason: "" }))).toBe("Say what the credit is for, in up to 200 characters.");
    expect(told(sample, typed({ amount: cents(0) }))).toBe("The amount must be above zero.");
    expect(told(sample, typed({ account: "2010" }))).toBe("A credit cannot be charged to Accounts Payable.");
    expect(told(sample, typed({ on: "2026-12-26" }))).toBe("A credit cannot be dated in the future.");
    expect(told(sample, typed({ vendorId: "tidewater", number: "cr-204" }))).toBe("Credit CR-204 is already in the books.");
    expect(told(sample, typed({ creditId: "credit-p-cascadia-credit-r2" }))).toBe("This credit cannot be entered again.");
  });

  it("keeps the day on its paper when that month is locked, and is posted today", () => {
    const { outcome } = must(sample, typed({ on: "2026-11-20" }));
    expect(outcome).toMatchObject({ credit: { on: "2026-11-20" }, entry: { postingDate: TODAY } });
  });

  it("counts with the others of its vendor, whoever typed them", () => {
    const { books } = must(sample, typed({ amount: cents(600_000) }), "tom");
    const second = typed({ creditId: "vc-2", number: "C-2", amount: cents(400_001) });
    expect(told(books, second, "tom")).toBe("Above 10,000.00, only an owner may do this.");
    expect(told(books, second, "elena")).toBe("done");
    expect(told(books, { ...second, vendorId: "quill" } as Command, "tom")).toBe("done");
  });

  it("does not let several vendors' credits explain a large deposit without an owner", () => {
    const line = { id: "big", on: TODAY, description: "DEPOSIT", amount: cents(1_200_000), revision: 1 };
    const first = must({ ...sample, bankLines: [...sample.bankLines, line] }, typed({ amount: cents(600_000) }), "tom").books;
    const { books } = must(first, typed({ creditId: "vc-2", vendorId: "quill", number: "C-2", amount: cents(600_000) }), "tom");
    const match: Command = { type: "match_bank_line", lineId: "big", revision: 1, match: { kind: "refunded", allocations: [{ creditId: "vc-1", amount: cents(600_000) }, { creditId: "vc-2", amount: cents(600_000) }] } };
    expect(told(books, match, "tom")).toBe("Above 10,000.00, only an owner may do this.");
    expect(told(books, match, "elena")).toBe("done");
  });

  it("is not paid out before its day", () => {
    const { books } = must(sample, typed({ amount: cents(64_000) }));
    const match: Command = { type: "match_bank_line", lineId: "line-40", revision: 1, match: { kind: "refunded", allocations: [{ creditId: "vc-1", amount: cents(64_000) }] } };
    expect(told(books, match)).toBe("Credit C-1 is dated after this money came.");
  });

  it("is told apart from one that looks the same", () => {
    const like = (number: string, amount: number, billDate: string) => creditsLikeTyped(sample, "tidewater", { number, amount: cents(amount), billDate });
    expect([like("CR 204", 1, TODAY), like("9", 18_650, "2026-12-16"), like("9", 18_650, TODAY), like("", 18_650, "2026-12-16")]).toEqual([["CR-204"], ["CR-204"], [], []]);
    expect(creditsLikeTyped(sample, "cascadia", { number: "cm 412", amount: cents(1), billDate: TODAY })).toEqual(["CM-412"]);
  });

  it("is for an owner above the limit", () => {
    expect(told(sample, typed({ amount: cents(1_000_001) }), "tom")).toBe("Above 10,000.00, only an owner may do this.");
    expect(told(sample, typed({ amount: cents(1_000_001) }), "elena")).toBe("done");
  });
});

describe("a credit in the queue", () => {
  const approve: Command = { type: "approve", proposalId: "p-cascadia-credit", revision: 1 };

  it("never posts by itself", () => {
    const proposal = findById(sample.proposals, "p-cascadia-credit");
    const easy = { ...sample, policy: { ...sample.policy, minConfidence: 0, autoLimit: cents(99_999_999) } };
    expect(proposal && assess(easy, proposal)).toMatchObject({ tier: 2, stops: [], doubts: [] });
  });

  it("becomes a credit, and goes back when it is undone", () => {
    const { books } = must(sample, approve);
    const proposal = findById(books.proposals, "p-cascadia-credit");
    expect(proposal).toMatchObject({ status: "APPROVED", creditId: "credit-p-cascadia-credit-r2" });
    expect(theCredit(books, proposal?.creditId)).toMatchObject({ number: "CM-412", amount: 74200, account: "1040", proposalId: "p-cascadia-credit" });
    const undone = must(books, { type: "undo", proposalId: "p-cascadia-credit", revision: 2 }).books;
    expect(theCredit(undone, proposal?.creditId).voided).toBe(true);
    expect(findById(undone.proposals, "p-cascadia-credit")).not.toHaveProperty("creditId");
  });

  it("is stopped when it is in the books already", () => {
    const { books } = must(sample, typed({ vendorId: "cascadia", number: "cm-412" }));
    expect(told(books, approve)).toBe("Credit cm-412 is already in the books.");
    const near = must(sample, typed({ vendorId: "cascadia", number: "CM 412" })).books;
    const proposal = findById(near.proposals, "p-cascadia-credit");
    expect(proposal && assess(near, proposal).doubts.map(({ kind }) => kind)).toEqual(["similar_credit"]);
  });
});

describe("using a credit", () => {
  it("pays part of a bill without an entry, and can be taken back", () => {
    const { books } = must(sample, use(sample, 10_000));
    expect(books.journal).toBe(sample.journal);
    expect(billIn(books)).toMatchObject({ credited: 10_000 });
    expect(creditLeft(theCredit(books))).toBe(8_650);
    const taken = must(books, { type: "take_back_credit_use", creditId: "vc-tidewater", revision: 2, useId: theCredit(books).uses[0]?.id ?? "" }).books;
    expect(billIn(taken)).toEqual({ ...bill, revision: bill.revision + 2 });
    expect(creditLeft(theCredit(taken))).toBe(18_650);
  });

  it("never covers more than is left or owed, nor another vendor's bill", () => {
    expect(told(sample, use(sample, 18_651))).toBe("Only 186.50 is left of this credit.");
    expect(told(sample, use(sample, 100, owed("quill").id))).toBe("This credit is from another vendor.");
    const nearly = must(sample, { type: "record_bill_payment", billId: bill.id, revision: bill.revision, amount: (amountDue(bill) - 100) as Cents, on: TODAY }).books;
    expect(told(nearly, use(nearly, 101))).toBe("Only 1.00 is still owed.");
    const paid = must(nearly, use(nearly, 100)).books;
    expect(cashAhead(paid, TODAY).days.flatMap(({ movements }) => movements.map(({ id }) => id))).not.toContain(bill.id);
  });

  it("holds both the bill and the credit in place", () => {
    const { books } = must(sample, use(sample, 10_000));
    expect(told(books, { type: "reverse", entryId: bill.entryId })).toBe("A credit is used on this bill. Take that back first.");
    expect(told(books, { type: "reverse", entryId: theCredit(books).entryId })).toBe("This credit is used on a bill. Take that back first.");
    const voided = must(sample, { type: "reverse", entryId: theCredit(sample).entryId }).books;
    expect(told(voided, use(voided, 100))).toBe("This credit was taken back.");
  });

  it("waits while the bill is in a payment that was not sent", () => {
    const reserved: Books = {
      ...sample,
      paymentRuns: [{ id: "run", number: 1, way: "FILE", status: "PREPARED", preparedBy: "tom", preparedAt: NOW, releases: [], revision: 1, items: [{ billId: bill.id, vendorId: bill.vendorId, number: bill.number, accountId: "va", amount: cents(100), last4: "1111", status: "OPEN" }] }],
    };
    expect(told(reserved, use(reserved, 100))).toBe("This bill is in payment 1, which was not sent yet. Cancel that first.");
  });
});

describe("a credit the vendor pays out", () => {
  const line = { id: "line-back", on: "2026-12-22", description: "ACH TIDEWATER PACKAGING", amount: cents(18_650), revision: 1 } as const;
  const books: Books = { ...sample, bankLines: [...sample.bankLines, line] };

  it("is suggested, matched and undone", () => {
    const suggestion = suggestMatch(books, line);
    expect(suggestion).toMatchObject({ isExact: false, match: { kind: "refunded", allocations: [{ creditId: "vc-tidewater", amount: 18_650 }] } });
    if (!suggestion) return;
    const matched = must(books, { type: "match_bank_line", lineId: line.id, revision: 1, match: suggestion.match });
    expect(matched.outcome.kind === "bank" && matched.outcome.entries[0]?.lines).toEqual([
      { account: "1010", debit: 18_650, credit: 0 },
      { account: "2010", debit: 0, credit: 18_650 },
    ]);
    expect(creditLeft(theCredit(matched.books))).toBe(0);
    expect(told(matched.books, { type: "reverse", entryId: theCredit(matched.books).entryId })).toBe("The vendor paid this credit out. Undo that match under Bank first.");
    const undone = must(matched.books, { type: "unmatch_bank_line", lineId: line.id, revision: 2 }).books;
    expect(theCredit(undone)).toMatchObject({ refunds: [] });
  });

  it("has to come to the line", () => {
    const match = (amount: number): Command => ({ type: "match_bank_line", lineId: line.id, revision: 1, match: { kind: "refunded", allocations: [{ creditId: "vc-tidewater", amount: cents(amount) }] } });
    expect(told(books, match(18_600))).toBe("0.50 is left to match.");
    expect(told(books, match(18_700))).toBe("Only 186.50 is left of credit CR-204.");
  });
});
