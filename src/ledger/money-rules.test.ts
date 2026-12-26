import { describe, expect, it } from "vitest";
import { NOW, TODAY } from "@/data/clock";
import { sampleBooks } from "@/data/seed";
import { type Books, type Proposal, type Vendor, findById } from "./books";
import { addDays } from "./calendar";
import { type Command, applyCommand } from "./commands";
import { cents } from "./money";
import { companyName, differInForm } from "./names";
import { type Assessment, assess } from "./policy";
import { workingSet } from "./working-set";

const sample = sampleBooks();
const run = (books: Books, command: Command, actorId = "elena") => applyCommand(books, command, { actorId, now: NOW });
const must = (books: Books, command: Command, actorId = "elena") => {
  const result = run(books, command, actorId);
  if (!result.ok) throw new Error(`${result.error.code}: ${result.error.message}`);
  return result.value;
};
const answer = (books: Books, command: Command, actorId = "elena") => {
  const result = run(books, command, actorId);
  return result.ok ? result.value.outcome.kind : result.error.message;
};
const get = (books: Books, id: string): Proposal => {
  const proposal = findById(books.proposals, id);
  if (!proposal) throw new Error(id);
  return proposal;
};
const approve = (books: Books, id: string, bankVerified = false): Command => ({ type: "approve", proposalId: id, revision: get(books, id).revision, bankVerified });
const undo = (books: Books, id: string): Command => ({ type: "undo", proposalId: id, revision: get(books, id).revision });
const withProposals = (books: Books, ...added: readonly Proposal[]): Books => ({ ...books, proposals: [...books.proposals.filter(({ id }) => !added.some((one) => one.id === id)), ...added] });
const vendorOf = (books: Books, id = "brightline"): Vendor | undefined => findById(books.vendors, id);

/** A bill that posts by itself unless something speaks against it. */
const usual: Proposal = {
  id: "p-usual", vendorId: "brightline", billNumber: "BF-91900", billDate: "2026-12-23", dueDate: "2027-01-06", account: "5090", amount: cents(65000), postingDate: TODAY,
  summary: "", rationale: "", receivedAt: NOW, document: { name: "usual.pdf", lines: [{ description: "Deliveries", amount: cents(65000) }] },
  bankLast4: "4402", status: "PENDING", approvals: [], revision: 1,
};
const judge = (proposal: Proposal, books = sample): Assessment => assess(withProposals(books, proposal), proposal);
const alone: Books = { ...sample, people: sample.people.filter((person) => person.id !== "tom") };
const id = "p-brightline-bank";

describe("changed bank details", () => {
  it("need two people at any amount, and take effect only then", () => {
    const first = must(sample, approve(sample, id, true), "tom");
    expect(first.outcome.kind).toBe("awaiting_second");
    expect(vendorOf(first.books)?.bankLast4).toBe("4402");
    expect(get(first.books, id).bankVerifiedBy).toBe("tom");
    const second = must(first.books, approve(first.books, id));
    expect(second.outcome.kind).toBe("posted");
    expect(vendorOf(second.books)).toMatchObject({ bankLast4: "7731", bankChanges: [{ from: "4402", proposalId: id }] });
  });

  it("need only one where nobody else may approve", () => {
    expect(answer(alone, approve(alone, id, true))).toBe("posted");
  });

  it("go back to what was there when the bill is undone or reversed", () => {
    const first = must(sample, approve(sample, id, true), "tom").books;
    const { books, outcome } = must(first, approve(first, id));
    expect(vendorOf(must(books, undo(books, id)).books)).toEqual(vendorOf(sample));
    if (outcome.kind !== "posted") throw new Error(outcome.kind);
    expect(vendorOf(must(books, { type: "reverse", entryId: outcome.entry.id }).books)).toEqual(vendorOf(sample));
  });

  it("leave no trace of a change that was undone after a later one", () => {
    const later: Proposal = { ...usual, id: "p-later", bankLast4: "9999" };
    let books = withProposals(alone, later);
    books = must(books, approve(books, id, true)).books;
    books = must(books, approve(books, "p-later", true)).books;
    books = must(books, undo(books, id)).books;
    expect(vendorOf(books)?.bankLast4).toBe("9999");
    books = must(books, undo(books, "p-later")).books;
    expect(vendorOf(books)).toEqual(vendorOf(sample));
  });

  it("need two people again when a vendor's first account was taken back", () => {
    const blank = { ...sample, vendors: sample.vendors.map((vendor) => (vendor.id === "brightline" ? { ...vendor, bankLast4: "" } : vendor)) };
    const bill = (name: string, bankLast4: string): Proposal => ({ ...usual, id: name, billNumber: name, bankLast4 });
    let books = withProposals(blank, bill("p-one", "4402"), bill("p-two", "4402"), bill("p-other", "9999"));
    books = must(books, approve(books, "p-one", true)).books;
    books = must(books, approve(books, "p-two")).books;
    books = must(books, undo(books, "p-one"), "tom").books;
    expect(vendorOf(books)?.bankLast4).toBe("");
    const swapped = must(books, approve(books, "p-other", true), "tom");
    expect(swapped.outcome.kind).toBe("awaiting_second");
    // The bill it came from may bring it back with one person, and what stood before counts again.
    books = must(books, approve(books, "p-one", true)).books;
    expect(vendorOf(books)).toMatchObject({ bankLast4: "4402", bankChanges: [{ from: "", proposalId: "p-one" }] });
  });

  it("are not read into a bill that names no account", () => {
    const silent = { ...usual, bankLast4: "" };
    expect(judge(usual).tier).toBe(1);
    expect(judge(silent)).toMatchObject({ tier: 2, stops: [], doubts: [{ kind: "no_account", onFile: "4402" }] });
    const books = withProposals(sample, silent);
    const { books: next, outcome } = must(books, approve(books, silent.id, true));
    expect(outcome.kind).toBe("posted");
    expect(vendorOf(next)).toEqual(vendorOf(sample));
    expect(get(next, silent.id).bankVerifiedBy).toBeUndefined();
  });
});

describe("a bill that may be another one again", () => {
  const doubts = (proposal: Proposal, books = sample) => judge(proposal, books).doubts.map(({ kind }) => kind);

  it.each(["bf 91388", "BF/91388", "BF–91388", "BF91388."])("goes to a person when its number is written %s", (billNumber) => {
    expect(doubts({ ...usual, billNumber })).toEqual(["similar_bill"]);
    expect(judge({ ...usual, billNumber }).tier).toBe(2);
  });

  it("goes to a person with the same amount on the same day", () => {
    expect(doubts({ ...usual, billDate: "2026-12-03", amount: cents(64285) })).toEqual(["similar_bill"]);
  });

  it("goes to a person when one like it waits or was rejected", () => {
    const other = { ...usual, id: "p-other", billNumber: "BF 91900", amount: cents(1) };
    const waiting = withProposals(sample, other);
    expect(doubts(usual, waiting)).toEqual(["similar_proposal"]);
    const rejected = must(waiting, { type: "reject", proposalId: other.id, revision: 1, reason: "Not ours" }).books;
    expect(doubts(usual, rejected)).toEqual(["similar_proposal"]);
    expect(assess(workingSet(withProposals(rejected, usual), NOW), usual)).toEqual(judge(usual, rejected));
  });

  it("does not take two numbers without any letter or digit for one", () => {
    expect(doubts({ ...usual, billNumber: "?" }, withProposals(sample, { ...usual, id: "p-other", billNumber: "#", amount: cents(1) }))).toEqual([]);
  });
});

describe("bills somebody added", () => {
  const posted = (name: string, amount: number, more: Partial<Proposal> = {}): Proposal => ({ ...usual, id: name, billNumber: name, amount: cents(amount), billDate: "2026-12-01", status: "APPROVED", addedBy: "tom", ...more });
  const own: Proposal = { ...usual, addedBy: "tom", amount: cents(500000), document: { name: "own.pdf", lines: [{ description: "Deliveries", amount: cents(500000) }] } };

  it("need somebody else once they pass the limit together", () => {
    const books = withProposals(sample, own, posted("one", 400000), posted("two", 100001));
    expect(assess(books, own)).toMatchObject({ secondPerson: "own", approvalsRequired: 2 });
    expect(assess(workingSet(books, NOW), own)).toEqual(assess(books, own));
    expect(answer(books, approve(books, own.id), "tom")).toBe("awaiting_second");
    // Whoever did not add them is the second person already.
    expect(answer(books, approve(books, own.id), "elena")).toBe("posted");
  });

  it.each([
    ["somebody else added", { addedBy: "elena" }],
    ["came from another vendor somebody else knows", { vendorId: "quill", approvals: [{ by: "elena", at: NOW }] }],
    ["came more than 30 days before", { receivedAt: `${addDays(TODAY, -31)}T10:00:00Z` }],
    ["were rejected", { status: "REJECTED" }],
  ] as const)("are not added to those that %s", (_, more) => {
    const books = withProposals(sample, own, posted("one", 900000, more));
    expect(assess(books, own).secondPerson).toBeNull();
  });

  it("count together over vendors nobody else has approved a bill of", () => {
    const by = (person: string) => [{ by: person, at: NOW }];
    const strangers: Books = { ...sample, vendors: [...sample.vendors, ...["x", "y", "z"].map((id) => ({ id, name: `Vendor ${id}`, bankLast4: "", bankChanges: [] }))] };
    const from = (vendorId: string, amount: number, more: Partial<Proposal> = {}) => posted(`of-${vendorId}`, amount, { vendorId, approvals: by("tom"), ...more });
    const third: Proposal = { ...own, vendorId: "z" };
    const seen = (vendorId: string, more: Partial<Proposal> = {}) => posted(`seen-${vendorId}`, 1, { vendorId, receivedAt: "2026-01-05T10:00:00Z", approvals: [...by("tom"), ...by("elena")], ...more });
    const why = (...others: readonly Proposal[]) => {
      // What the sample's own bill from this person comes to does not count: its vendor is known.
      const books = withProposals(strangers, third, seen("brightline"), ...others);
      const { secondPerson } = assess(books, third);
      expect(assess(workingSet(books, NOW), third).secondPerson).toBe(secondPerson);
      return secondPerson;
    };
    expect(why(from("x", 400000), from("y", 100001))).toBe("spread");
    expect(why(from("x", 400000), from("y", 100000))).toBeNull();
    // An automatic posting is nobody's approval, and a credit says nothing about where money goes.
    expect(why(from("x", 400000), from("y", 100001, { status: "AUTO_APPLIED", approvals: [] }))).toBe("spread");
    expect(why(from("x", 400000), from("y", 100001), seen("z", { kind: "CREDIT" }))).toBe("spread");
    // Somebody else knows one of the others, or the vendor of this one.
    expect(why(from("x", 400000), from("y", 100001), seen("x"))).toBeNull();
    expect(why(from("x", 400000), from("y", 100001), seen("z"))).toBeNull();
    expect(why(from("x", 900000, { receivedAt: `${addDays(TODAY, -31)}T10:00:00Z` }))).toBeNull();
    expect(why(from("x", 900000, { addedBy: "elena", approvals: by("elena") }))).toBeNull();
  });

  it("do not post by themselves then", () => {
    const small: Proposal = { ...usual, addedBy: "tom" };
    expect(judge(small).tier).toBe(1);
    expect(judge(small, withProposals(sample, posted("one", 950000))).tier).toBe(2);
  });
});

describe("large amounts without a bill", () => {
  const strict: Books = { ...sample, policy: { ...sample.policy, dualApprovalAbove: cents(10000), autoLimit: cents(10000) } };
  const refusal = "Above 100.00, only an owner may do this.";
  const overdue = strict.invoices.find((invoice) => invoice.customerId === "bluebird");
  const direct = strict.bankLines.find((line) => line.description === "TRANSFER REF 88213");
  if (!overdue || !direct) throw new Error("The sample lacks them");
  const on = { invoiceId: overdue.id, revision: overdue.revision };

  it.each<[string, Command]>([
    ["credit", { type: "credit_invoice", ...on, amount: cents(10001), reason: "Damaged" }],
    ["write-off", { type: "write_off_invoice", ...on }],
    ["void", { type: "void_invoice", ...on }],
    ["match with an account", { type: "match_bank_line", lineId: direct.id, revision: direct.revision, match: { kind: "account", account: "4010" } }],
  ])("are for an owner: %s", (_, command) => {
    expect(answer(strict, command, "tom")).toBe(refusal);
    expect(run(strict, command, "elena").ok).toBe(true);
    expect(run(sample, command, "tom").ok).toBe(true);
  });

  it("cannot be credited bit by bit", () => {
    const credited = must(strict, { type: "credit_invoice", ...on, amount: cents(10000), reason: "Damaged" }, "tom").books;
    expect(answer(credited, { type: "credit_invoice", ...on, revision: on.revision + 1, amount: cents(1), reason: "More" }, "tom")).toBe(refusal);
  });

  it("cannot hide in a fee", () => {
    const line = { id: "line-fee", on: TODAY, description: "PAYOUT", amount: cents(270000), revision: 1 };
    const batch = { id: "cards-fee", on: TODAY, amount: cents(300000), fee: cents(7800), entryId: "je-1" };
    const books = { ...strict, bankLines: [...strict.bankLines, line], cardBatches: [...strict.cardBatches, batch] };
    const command: Command = { type: "match_bank_line", lineId: line.id, revision: 1, match: { kind: "clearing", itemIds: [batch.id], acceptFee: true } };
    expect(answer(books, command, "tom")).toBe(refusal);
    expect(run(books, command, "elena").ok).toBe(true);
  });
});

it("refuses a bill dated ahead", () => {
  const terms = { ...get(sample, "p-meridian"), postingDate: addDays(TODAY, 1) };
  expect(answer(sample, { type: "approve", proposalId: "p-meridian", revision: 1, terms })).toBe("A bill cannot be posted in the future.");
});

it("keeps an invoice apart from another whose id looks like one of its payments", () => {
  const terms = { customerId: "juniper", issueDate: TODAY, dueDate: TODAY, taxBps: 0, items: [{ description: "Bags", quantity: 1, unitPrice: cents(5000) }] } as const;
  let books = sample;
  for (const invoiceId of ["B", "B-payment-1", "invoice-B"]) books = must(books, { type: "finalize_invoice", invoiceId, revision: 0, terms }).books;
  const entries = books.lastEntry;
  books = must(books, { type: "record_payment", invoiceId: "B", revision: 1, amount: cents(5000), on: TODAY }).books;
  expect(books.lastEntry).toBe(entries + 1);
  expect(new Set(books.journal.map((entry) => entry.idempotencyKey)).size).toBe(books.journal.length);
});

describe("company names", () => {
  it.each([["Meridian Supply", "MERIDIAN  SUPPLY."], ["Müller Söhne", "müller söhne"], ["山田商店", " 山田商店 "], ["Acme Incorporated", "Acme, Inc."]])("%s is %s", (one, other) => {
    expect(companyName(one)).toEqual(companyName(other));
  });
  it.each([["山田商店", "佐藤商店"], ["Кофе Дом", "Чай Дом"], ["★", "☆"]])("%s is not %s", (one, other) => {
    expect(companyName(one).base).not.toBe(companyName(other).base);
  });
  it("Acme Inc and Acme LLC differ only in form, which a person has to see", () => {
    expect(differInForm("Acme Inc", "Acme LLC")).toBe(true);
    const books = { ...sample, vendors: [...sample.vendors, { id: "v-one", name: "Acme Inc", bankLast4: "1111", bankChanges: [] }, { id: "v-two", name: "Acme LLC", bankLast4: "", bankChanges: [] }] };
    expect(judge({ ...usual, vendorId: "v-two", bankLast4: "" }, books).doubts.map(({ kind }) => kind)).toEqual(["no_account", "similar_vendor"]);
  });
});
