import { SYSTEM_CHART } from "@/ledger/accounts";
import { describe, expect, it } from "vitest";
import { type BankFile, writeBankFile } from "@/ledger/bank-file";
import { isBankingDay } from "@/ledger/banking-days";
import { cents } from "@/ledger/money";
import { readSpan } from "@/ledger/spans";
import { agingOf, unexplained } from "@/ledger/aging";
import { statementOf } from "@/ledger/customer-statement";
import { totalsOf } from "@/ledger/statements";
import { vendorPaymentsOf, vendorTotalsOf } from "@/ledger/vendor-tax";
import { activityOf } from "@/ledger/activity";
import type { Books, Slice } from "@/ledger/books";
import { applyCommand } from "@/ledger/commands";
import type { BankMatch } from "@/ledger/bank";
import { type History, pageOf } from "@/ledger/history";
import { type IsoDate, addDays } from "@/ledger/calendar";
import { journalCsv } from "@/ledger/journal-csv";
import { suggestMatch } from "@/ledger/matching";
import { assess } from "@/ledger/policy";
import { searchBooks } from "@/ledger/search";
import { closureOf, workingSet } from "@/ledger/working-set";
import { NOW, TODAY } from "./clock";
import { callFor, pathOf, pathTo } from "./http-client";
import { sampleFile } from "./sample-file";
import { sampleBooks } from "./seed";
import { serviceBooks } from "./service-books";
import { ServiceWalker } from "./service-walker";
import { BankWalker } from "./bank-walker";
import { paymentBooks } from "./payment-books";
import { PaymentWalker } from "./payment-walker";
import { takenBackBooks } from "./taken-back-books";
import { AccountWalker, DepositWalker, RepeatingWalker, SpreadingWalker, VendorWalker, Walker } from "./walker";

/**
 * The server has the same rules, written in Crystal. These files hold it to them: the sample company it hands out, and
 * walks through it with what this side answered at each step. `npx vitest run -u` writes them after a rule changes, and
 * the server's specs then fail until it follows.
 */
const SAMPLE = "../../server/src/db/sample_books.json";
const WALKS = "../../server/spec/fixtures/walks.json";
/** The same from a company that is paid online, with the books it starts from. */
const SERVICE_WALKS = "../../server/spec/fixtures/service-walks.json";

/** The same from a company whose bank took lines back. */
const BANK_WALKS = "../../server/spec/fixtures/bank-walks.json";

/** The same from a company that pays its vendors. */
const PAYMENT_WALKS = "../../server/spec/fixtures/payment-walks.json";

/** The same span of the sample's journal, as both sides write it for a spreadsheet. */
const JOURNAL_FILE = "../../server/spec/fixtures/journal.csv";

/** What a bank is sent, and the days it does not work. */
const BANK_FILES = "../../server/spec/fixtures/bank-files.json";
const FIRST_DAY: IsoDate = "2026-01-01";
const DAYS = 8 * 366;

const bankFile = (count: number, balanced: boolean): BankFile => ({
  settings: {
    bankName: "First Bank of Portland", routing: "021000021", originId: "123456789", companyId: balanced ? "123456789" : "1234567890", companyName: "Meridian Goods, Inc.",
    ...(balanced ? { balancedBy: { routing: "021000021", number: "777000", kind: "SAVINGS" } } : {}),
  },
  number: 1000 + count, createdOn: "2026-12-24", createdAt: "0930", modifier: "B", payOn: "2026-12-28",
  payments: Array.from({ length: count }, (_, index) => ({
    holder: ["Café Brûlé & Söhne", "Sam Rivera", "Ørsted ﬁlms ß / Straße 7", "日本 Paper"][index % 4] ?? "",
    account: { routing: ["011401533", "091000019", "322271627"][index % 3] ?? "", number: String(5_550_042 + index), kind: index % 5 === 0 ? "SAVINGS" as const : "CHECKING" as const },
    business: index % 3 !== 1, amount: cents(123_456 + index * 1_001), reference: `INV_${index}/2026 – a long one`,
  })),
});

const WALK_COUNT = 24;
const ACCOUNT_WALK_COUNT = 8;
const VENDOR_WALK_COUNT = 8;
const DEPOSIT_WALK_COUNT = 20;
const REPEATING_WALK_COUNT = 6;
const SPREADING_WALK_COUNT = 6;
const SERVICE_WALK_COUNT = 16;
const BANK_WALK_COUNT = 6;
const PAYMENT_WALK_COUNT = 15;
const STEPS = 60;
const JUDGE_EVERY = 10;

/** Only what differs from the start, so the file stays small enough to read. */
function changes(from: Books, to: Books, rows: readonly Row[]) {
  const LISTS = ["vendors", ...rows, "customers", "repeating", "paymentRuns"] as const;
  const before = new Map<string, string>();
  for (const list of LISTS) for (const item of from[list]) before.set(`${list}/${item.id}`, JSON.stringify(item));
  const policy = JSON.stringify(from.policy) === JSON.stringify(to.policy) ? {} : { policy: to.policy };
  const letterhead = JSON.stringify(from.letterhead) === JSON.stringify(to.letterhead) ? {} : { letterhead: to.letterhead };
  const accounts = JSON.stringify(from.accounts) === JSON.stringify(to.accounts) ? {} : { accounts: to.accounts };
  // Only a payment to a vendor that was taken back ever leaves.
  const kept = new Set(to.billPayments.map(({ id }) => id));
  const gone = from.billPayments.map(({ id }) => id).filter((id) => !kept.has(id));
  const { balances, lastEntry, lastInvoice, lastRequest, lastRun, bankBalance } = to;
  return { ...accounts, ...policy, ...letterhead, ...(gone.length > 0 ? { gone } : {}), balances, lastEntry, lastInvoice, lastRequest, lastRun, bankBalance, ...Object.fromEntries(LISTS.map((list) => [list, to[list].filter((item) => before.get(`${list}/${item.id}`) !== JSON.stringify(item))])) };
}
type Row = keyof Slice;
/** Without the lists that only a company with a payment service has, which would say the same in every step. */
const PLAIN = ["journal", "bills", "proposals", "invoices", "bankLines", "cardBatches", "billPayments", "vendorCredits", "deposits", "depositRequests"] as const satisfies readonly Row[];
const PAYING = [...PLAIN, "sweeps"] as const satisfies readonly Row[];
const ONLINE = [...PLAIN, "payouts", "movements"] as const satisfies readonly Row[];

const exactly = (match: BankMatch): string | undefined => (match.kind === "clearing" ? match.itemIds[0] : match.kind === "payout" ? match.payoutId : undefined);

/** What may happen by itself: how each bill is judged, and which bank lines have one exact answer. */
function judge(books: Books) {
  return {
    proposals: books.proposals.map((proposal) => {
      const { tier, confidence, approvalsRequired, secondPerson, stops, doubts, signals } = assess(books, proposal);
      return { id: proposal.id, tier, confidence, approvalsRequired, secondPerson, doubts: doubts.map(({ kind }) => kind), stops: stops.map(({ kind }) => kind), passed: signals.filter(({ passed }) => passed).map(({ id }) => id) };
    }),
    bankLines: books.bankLines.map((line) => {
      const suggestion = suggestMatch(books, line);
      return { id: line.id, ...(suggestion?.isExact ? { exact: exactly(suggestion.match) } : {}) };
    }),
  };
}

/** Which rows of each list were sent. Their contents are compared at the end of the walk. */
const idsIn = (slice: Slice, rows: readonly Row[]) => Object.fromEntries(rows.map((list) => [list, slice[list].map(({ id }) => id)]));

const HISTORIES: readonly History[] = [
  { list: "entries" }, { list: "entries", account: "1010" }, { list: "bills", show: "all" }, { list: "bills", show: "paid" }, { list: "invoices" }, { list: "bankLines" }, { list: "vendorCredits" }, { list: "deposits" }, { list: "depositRequests" },
  { list: "bills", show: "all", vendorId: "brightline" }, { list: "bills", show: "paid", vendorId: "brightline" }, { list: "vendorCredits", vendorId: "tidewater" }, { list: "invoices", customerId: "parallel" }, { list: "deposits", customerId: "parallel" }, { list: "depositRequests", customerId: "parallel" },
];
const SPANS = ["2026-09", "2026-12", "2026-Q4", "2026", "2027", "2026-10-10_2026-11-17"].flatMap((key) => readSpan(key) ?? []);
const AGED_DAYS: readonly IsoDate[] = ["2026-10-31", "2026-11-30", "2026-12-15", "2026-12-22", TODAY];
const ACCOUNT_DAYS: readonly (readonly [IsoDate, IsoDate])[] = [["2026-10-10", "2026-11-30"], ["2026-12-01", "2026-12-31"]];
const SEARCHES = ["a", "INV", "10", " northline ", "card", "18.00", "draft invoice", "reversal of", "%", "gas_", "1,2"];

/** What can be read of the books besides the part that matters now. */
function reading(books: Books, rows: readonly Row[]) {
  const lists = ["journal", "bills", "invoices", "bankLines", "proposals", "vendorCredits", "deposits", "depositRequests"] as const;
  return {
    pages: HISTORIES.map((history) => {
      const pages: object[] = [];
      let next: string | undefined;
      do {
        const page = pageOf(books, history, next);
        if (!page.ok) throw new Error(page.error.message);
        next = page.value.next;
        pages.push({ rows: idsIn(page.value.rows, rows), ...(next ? { next } : {}) });
      } while (next);
      return { path: pathOf(history), pages };
    }),
    opened: lists.flatMap((list) =>
      books[list].filter((_, index) => index % 9 === 4).map(({ id }) => ({ path: pathTo({ list, id }), rows: idsIn(closureOf(books, { [list]: [id] }), rows) })),
    ),
    activity: activityOf(books.journal, TODAY),
    totals: SPANS.map(({ from, to }) => totalsOf(books.journal, from, to)),
    // A match in the bank that was undone leaves the interface's books, so on a day in between only the balance can agree.
    aging: AGED_DAYS.flatMap((on) => (["receivables", "payables"] as const).map((side) => {
      const { documents, ...aging } = agingOf(books, side, on);
      return { ...aging, ...(unexplained({ ...aging, documents }) === 0 ? { documents } : {}) };
    })),
    statements: books.customers.flatMap(({ id }) => ACCOUNT_DAYS.map(([from, to]) => statementOf(books, id, from, to, TODAY))),
    vendorTotals: [2025, 2026, 2027].map((year) => vendorTotalsOf(books, year)),
    vendorPayments: books.vendors.map(({ id }) => ({ vendorId: id, payments: vendorPaymentsOf(books, id, 2026) })),
    searches: SEARCHES.map((text) => ({ text, rows: idsIn(searchBooks(books, text), rows) })),
  };
}

function walk(seed: number, start: Books, walker: Walker, rows: readonly Row[]) {
  let books = start;
  const steps = Array.from({ length: STEPS }, (_, index) => {
    const actor = walker.actor();
    const command = walker.next(books);
    const applied = applyCommand(books, command, { actorId: actor, now: NOW });
    if (applied.ok) books = applied.value.books;
    const judged = index % JUDGE_EVERY === 0 ? { judged: { ...judge(books), part: idsIn(workingSet(books, NOW), rows) } } : {};
    return { actor, type: command.type, ...callFor(command), ...(applied.ok ? { outcome: applied.value.outcome } : { error: applied.error }), ...judged };
  });
  return { seed, steps, changes: changes(start, books, rows), reading: reading(books, rows) };
}

describe("what the server is held to", () => {
  it("the sample company", async () => {
    await expect(`${JSON.stringify(sampleBooks(), null, 1)}\n`).toMatchFileSnapshot(SAMPLE);
  });

  it("the journal as a file", async () => {
    await expect(journalCsv(SYSTEM_CHART, sampleBooks().journal, "2026-10-01" as IsoDate, "2026-12-31" as IsoDate)).toMatchFileSnapshot(JOURNAL_FILE);
  });

  it("files for a bank, and the days it does not work", async () => {
    const files = [bankFile(1, false), bankFile(6, false), bankFile(6, true), bankFile(100, true)].map((file) => ({ file, written: writeBankFile(file) }));
    const closed = Array.from({ length: DAYS }, (_, index) => addDays(FIRST_DAY, index)).filter((day) => !isBankingDay(day));
    await expect(`${JSON.stringify({ files, days: { from: FIRST_DAY, count: DAYS, closed } })}\n`).toMatchFileSnapshot(BANK_FILES);
  });

  it("walks that reach every command, done and refused", { timeout: 60_000 }, async () => {
    const walks = Array.from({ length: WALK_COUNT }, (_, index) => walk(index + 1, sampleBooks(), new Walker(index + 1), PLAIN))
      .concat(Array.from({ length: ACCOUNT_WALK_COUNT }, (_, index) => walk(WALK_COUNT + index + 1, sampleBooks(), new AccountWalker(index + 1), PLAIN)))
      .concat(Array.from({ length: VENDOR_WALK_COUNT }, (_, index) => walk(WALK_COUNT + ACCOUNT_WALK_COUNT + index + 1, sampleBooks(), new VendorWalker(index + 1), PLAIN)))
      .concat(Array.from({ length: DEPOSIT_WALK_COUNT }, (_, index) => walk(WALK_COUNT + ACCOUNT_WALK_COUNT + VENDOR_WALK_COUNT + index + 1, sampleBooks(), new DepositWalker(index + 1), PLAIN)))
      .concat(Array.from({ length: REPEATING_WALK_COUNT }, (_, index) => walk(WALK_COUNT + ACCOUNT_WALK_COUNT + VENDOR_WALK_COUNT + DEPOSIT_WALK_COUNT + index + 1, sampleBooks(), new RepeatingWalker(index + 1), PLAIN)))
      .concat(Array.from({ length: SPREADING_WALK_COUNT }, (_, index) => walk(WALK_COUNT + ACCOUNT_WALK_COUNT + VENDOR_WALK_COUNT + DEPOSIT_WALK_COUNT + REPEATING_WALK_COUNT + index + 1, sampleBooks(), new SpreadingWalker(index + 1), PLAIN)));
    const steps = walks.flatMap((each) => each.steps);
    const reached = (did: boolean) => new Set(steps.filter((step) => "outcome" in step === did).map((step) => step.type));
    expect([...reached(true)].sort()).toEqual([
      "add_account", "add_customer", "add_vendor", "approve", "change_account", "change_customer", "change_letterhead", "change_policy", "change_vendor", "change_vendor_tax", "credit_invoice", "finalize_invoice", "mark_card_payment", "match_bank_line", "pause_repeating", "record_bill_payment", "record_payment", "record_vendor_credit", "reject", "remove_account", "request_deposit", "resume_repeating", "reverse", "reverse_bill_payment", "reverse_payment",
      "save_invoice", "save_repeating", "stop_repeating", "take_back_credit_use", "take_back_deposit_use", "undo", "unmatch_bank_line", "use_deposit", "use_vendor_credit", "void_invoice", "withdraw_deposit_request", "write_off_invoice",
    ]);
    const codes = new Set(steps.flatMap((step) => ("error" in step ? [step.error.code] : [])));
    expect([...codes].sort()).toEqual([
      "already_decided", "bank_unverified", "duplicate_bill", "invalid_input", "not_allowed", "not_found", "not_reversible", "overpaid", "period_closed",
      "same_approver", "stale", "unbalanced", "wrong_state",
    ]);
    const judged = steps.flatMap((step) => ("judged" in step && step.judged ? [step.judged] : []));
    expect(new Set(judged.flatMap(({ proposals }) => proposals.map(({ tier }) => tier)))).toEqual(new Set([1, 2, 3]));
    expect(new Set(judged.flatMap(({ proposals }) => proposals.map(({ secondPerson }) => secondPerson)))).toEqual(new Set([null, "amount", "bank", "own", "spread"]));
    expect(new Set(judged.flatMap(({ proposals }) => proposals.flatMap(({ doubts }) => doubts)))).toEqual(new Set(["no_account", "split"]));
    const posted = steps.flatMap((step) => ("outcome" in step && step.outcome.kind === "posted" && step.outcome.proposal.split ? [step.outcome.entry.lines.length] : []));
    expect(posted.length).toBeGreaterThan(5);
    expect(steps.some((step) => "error" in step && step.error.message === "The parts must come to the amount of the bill.")).toBe(true);
    const outcomes = steps.flatMap((step) => ("outcome" in step ? [step.outcome] : []));
    expect(outcomes.filter((outcome) => outcome.kind === "posted" && outcome.proposal.creditId).length).toBeGreaterThan(3);
    expect(outcomes.filter((outcome) => outcome.kind === "bank" && outcome.line.match?.how.kind === "refunded").length).toBeGreaterThan(3);
    const refusals = new Set(steps.flatMap((step) => ("error" in step ? [step.error.message.replace(/\d[\d,.]*\d|\d/g, "0")] : [])));
    const wanted = [
      "This vendor does not exist.", "Say what the credit is for, in up to 0 characters.", "Only 0 is left of this credit.", "Only 0 is still owed.", "This credit is from another vendor.",
      "A credit is used on this bill. Take that back first.", "This credit is used on a bill. Take that back first.", "The vendor paid this credit out. Undo that match under Bank first.",
      "This credit was taken back.", "A credit cannot be dated in the future.", "Money going out does not pay a credit out.",
      "0 is Software already.", "0 is called Software already.", "An account number has 0 to 0 digits and does not start with 0.",
      "Only an asset can be kept for years, and only a liability can be a loan.", "Accounts that came with Northstar can be retired, but not removed.",
      "An invoice cannot be for Sales Returns.",
      "Bills are due after 0 to 0 days.", "This is not a phone number.", "This is not an email address.", "This vendor cannot be added again.", "This vendor is not in these books.",
      "This deposit does not exist.", "This deposit changed while you were looking. Review it again.", "This deposit was taken back.", "This deposit is from another customer.", "This deposit is not used there.",
      "This invoice is closed, so the deposit stays on it.", "Only 0 is left of this deposit.", "Only 0 is left of this deposit. Take back what was used of it first.", "One of these deposits does not exist.",
      "The same deposit is chosen twice.", "Money coming in does not pay a deposit back.", "This deposit came after this money left.", "Choose whose deposit this is.",
      "This deposit is used on an invoice. Take that back first.", "Some of this deposit was paid back. Take that back first.", "A deposit is used on this invoice. Take that back first.",
      "This deposit request does not exist.", "This deposit request exists already.", "This deposit request is not open.", "This deposit request is for another customer.",
      "This request is for 0. Keep the money without it, then withdraw the request.", "The day to pay by has passed.", "Say in up to 0 characters what the deposit is for.",
      "This deposit request changed while you were looking. Review it again.",
      "This repeating invoice does not exist.", "This repeating invoice changed while you were looking. Review it again.", "This repeating invoice was stopped.",
      "This repeating invoice is not active.", "This repeating invoice is not paused.", "This customer has no email address, so nothing can be sent.",
      "The first day has passed.", "The first day is too far ahead.", "The last day is before the first.",
      "This payment is not on the bill.", "Give the vendor a name, without a link.", "A legal name has up to 0 characters.",
    ];
    expect(wanted.filter((told) => ![...refusals].some((refusal) => refusal === told))).toEqual([]);
    expect([...refusals].some((told) => told.endsWith(" is a vendor already."))).toBe(true);
    expect([...refusals].some((told) => told.endsWith(" is retired. Choose another account."))).toBe(true);
    expect([...refusals].some((told) => told.startsWith("A draft invoice uses ") || told.startsWith("A bill that waits in the queue uses "))).toBe(true);
    expect(judged.some(({ bankLines }) => bankLines.some((line) => "exact" in line))).toBe(true);
    await expect(`${JSON.stringify({ walks })}\n`).toMatchFileSnapshot(WALKS);
  });

  it("walks of a company that is paid online", async () => {
    const start = serviceBooks();
    const walks = Array.from({ length: SERVICE_WALK_COUNT }, (_, index) => walk(index + 1, start, new ServiceWalker(index + 1), ONLINE));
    const steps = walks.flatMap((each) => each.steps);
    const refusals = new Set(steps.flatMap((step) => ("error" in step ? [step.error.message] : [])));
    for (const told of [
      "Match the payout before this one first.", "Say first what the unexplained money in this payout is.", "Undo the match of the payout after this one first.",
      "Square could not send this payout.", "This payout is already matched.", "This payment is part of a payout, so it stays.", "This is matched to the bank. Undo the match first.",
      "This is more than the invoice was for. Choose an account.", "Only money given back on an invoice is a return. Choose an account.", "Nothing is left to say about this.",
      "Choose whose deposit this is.", "This gives no deposit back. Choose an account.", "This deposit is used on an invoice. Take that back first.", "Some of this deposit was paid back. Take that back first.",
      "Above 10,000.00, only an owner may do this.", "One of these lies at a service. Match its payout instead.",
    ]) expect([...refusals]).toContain(told);
    const matched = new Set(steps.flatMap((step) => ("outcome" in step && step.outcome.kind === "bank" && step.outcome.line.match?.how.kind === "payout" ? [step.outcome.line.match.how.payoutId] : [])));
    expect([...matched].sort()).toEqual(["po-below", "po-mixed", "po-plain", "wd-1", "wd-2"]);
    await expect(`${JSON.stringify({ start, walks })}\n`).toMatchFileSnapshot(SERVICE_WALKS);
  });

  it("walks of a company whose bank took lines back", async () => {
    const start = takenBackBooks();
    const walks = Array.from({ length: BANK_WALK_COUNT }, (_, index) => walk(index + 1, start, new BankWalker(index + 1), PLAIN));
    const steps = walks.flatMap((each) => each.steps);
    const refusals = new Set(steps.flatMap((step) => ("error" in step ? [step.error.message] : [])));
    for (const told of ["The other bank line does not exist.", "Only a line and the one that takes it back cancel each other out.", "Undo the match of the other line first."]) {
      expect([...refusals]).toContain(told);
    }
    const cancelled = steps.filter((step) => "outcome" in step && step.outcome.kind === "bank" && step.outcome.line.match?.how.kind === "cancel");
    expect(cancelled.length).toBeGreaterThan(5);
    await expect(`${JSON.stringify({ start, walks })}\n`).toMatchFileSnapshot(BANK_WALKS);
  });

  it("walks of a company that pays its vendors", async () => {
    const start = paymentBooks();
    const walks = Array.from({ length: PAYMENT_WALK_COUNT }, (_, index) => walk(index + 1, start, new PaymentWalker(index + 1), PAYING));
    const steps = walks.flatMap((each) => each.steps);
    const reached = new Set(steps.flatMap((step) => ("outcome" in step && step.outcome.kind === "payments" ? [`${step.type} ${step.outcome.run.status}`] : [])));
    expect([...reached].sort()).toEqual([
      "cancel_payments CANCELLED", "cancel_payments SENT", "confirm_file SENT", "prepare_payments PREPARED", "release_payments PREPARED", "release_payments RELEASED",
    ]);
    const refusals = steps.flatMap((step) => ("error" in step ? [step.error.message.replace(/\d+(,\d+)*/g, "0")] : []));
    const wanted = [
      "This payment does not exist.", "This payment changed while you were looking. Review it again.", "One of these bills does not exist.", "The amount must be above zero.",
      "Choose the bills to pay.", "There is no file for this payment.", "The same bill is chosen twice.", "This payment was prepared already.",
      "This bill is in payment 0, which was not sent yet. Cancel that first.", "This payment does not wait to be released.", "You already released this. It needs a second person.",
      "This was sent already.", "This was cancelled already.", "Only a released file can have been sent.", "A payment cannot be dated in the future.", "This is before the payment was released.",
      "This payment was sent to a bank account, so it was not by card.", "This payment came back already.", "Match the line that took this payment first.", "A payment on this line came back. Undo the match of its return first.",
    ];
    expect(wanted.filter((told) => !refusals.includes(told))).toEqual([]);
    expect(refusals.some((told) => told.startsWith("Nobody has confirmed where "))).toBe(true);
    const returned = steps.filter((step) => "outcome" in step && step.outcome.kind === "bank" && step.outcome.line.match?.how.kind === "returned");
    expect(returned.length).toBeGreaterThan(3);
    const judged = steps.flatMap((step) => ("judged" in step && step.judged ? step.judged.proposals : []));
    expect(judged.some(({ id, tier, doubts, passed }) => id === "p-tidewater" && tier === 2 && doubts.join() === "typed" && !passed.includes("document"))).toBe(true);
    const sweeps = new Set(start.sweeps.map(({ id }) => id));
    const settled = steps.flatMap((step) => ("outcome" in step && step.outcome.kind === "bank" && step.outcome.line.match?.how.kind === "clearing" ? step.outcome.line.match.how.itemIds.filter((id) => sweeps.has(id)) : []));
    expect(new Set(settled)).toEqual(sweeps);
    // Some of its bills were paid already.
    expect(steps.some((step) => step.type === "cancel_payments" && "outcome" in step && step.outcome.kind === "payments" && step.outcome.run.status === "SENT")).toBe(true);
    // The file of the one that waits.
    const released = applyCommand(start, { type: "release_payments", runId: "run-waiting", revision: 1 }, { actorId: "elena", now: NOW });
    if (!released.ok) throw new Error(released.error.message);
    const file = sampleFile(released.value.books, "run-waiting");
    if (!file.ok) throw new Error(file.error.message);
    await expect(`${JSON.stringify({ start, walks, file: file.value })}\n`).toMatchFileSnapshot(PAYMENT_WALKS);
  });
});
