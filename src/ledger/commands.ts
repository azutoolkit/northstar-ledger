import { type AccountCommand, type AccountOutcome, applyAccountCommand } from "./own-accounts";
import { type Bill, type Books, type Proposal, type ProposalTerms, type Vendor, findById, isCredit, vendorName } from "./books";
import { dateOf } from "./calendar";
import { type RequestCommand, type RequestOutcome, applyRequestCommand } from "./deposit-requests";
import { type DepositCommand, type DepositOutcome, applyDepositCommand } from "./deposits";
import { type CloseCommand, type CloseOutcome, lockMonth } from "./closing";
import { type CompanyCommand, type CompanyOutcome, applyCompanyCommand } from "./company";
import { type InvoiceCommand, type InvoiceOutcome, applyInvoiceCommand } from "./invoicing";
import { type JournalEntry, type SourceType, findReversal, post, reversedLines } from "./journal";
import { type MovementCommand, type MovementOutcome, applyMovementCommand } from "./deciding";
import { MOST, ZERO } from "./money";
import { reservedIn, whyReserved } from "./payment-runs";
import { type BillCommand, type BillOutcome, applyBillCommand } from "./paying";
import { bankChangeOf, findStops, whySecondPerson } from "./policy";
import { type PaymentCommand, type PaymentOutcome, applyPaymentCommand } from "./releasing";
import { type BankCommand, type BankOutcome, applyBankCommand } from "./reconciling";
import { type RepeatingCommand, type RepeatingOutcome, applyRepeatingCommand } from "./repeating";
import { type Result, fail, ok } from "./result";
import { billLines, sameCharge, settledCharge } from "./splitting";
import { type VendorCredit, type VendorCreditCommand, type VendorCreditOutcome, applyVendorCreditCommand, postCredit, removableCredit } from "./vendor-credits";
import { type VendorCommand, type VendorOutcome, applyVendorCommand } from "./vendors";
import type { Ref } from "./working-set";

export type Command =
  | {
      readonly type: "approve";
      readonly proposalId: string;
      readonly revision: number;
      readonly terms?: ProposalTerms;
      readonly bankVerified?: boolean;
    }
  | { readonly type: "reject"; readonly proposalId: string; readonly revision: number; readonly reason: string }
  | { readonly type: "undo"; readonly proposalId: string; readonly revision: number }
  | { readonly type: "reverse"; readonly entryId: string }
  | InvoiceCommand
  | BillCommand
  | DepositCommand
  | RequestCommand
  | RepeatingCommand
  | VendorCreditCommand
  | VendorCommand
  | PaymentCommand
  | BankCommand
  | MovementCommand
  | CloseCommand
  | CompanyCommand
  | AccountCommand;

export type Outcome =
  | { readonly kind: "posted"; readonly proposal: Proposal; readonly entry: JournalEntry }
  | { readonly kind: "awaiting_second"; readonly proposal: Proposal }
  | { readonly kind: "rejected"; readonly proposal: Proposal }
  | { readonly kind: "reopened"; readonly proposal: Proposal; readonly reversal?: JournalEntry }
  | { readonly kind: "reversed"; readonly reversal: JournalEntry }
  | InvoiceOutcome
  | BillOutcome
  | DepositOutcome
  | RequestOutcome
  | RepeatingOutcome
  | VendorCreditOutcome
  | VendorOutcome
  | PaymentOutcome
  | BankOutcome
  | MovementOutcome
  | CloseOutcome
  | CompanyOutcome
  | AccountOutcome;

/** The document a command is about, for those that are about one. */
export function subjectOf(command: Command): Ref | null {
  if ("proposalId" in command) return { list: "proposals", id: command.proposalId };
  if ("entryId" in command) return { list: "journal", id: command.entryId };
  // Before the bill it is used on, which comes along with it.
  if ("creditId" in command) return { list: "vendorCredits", id: command.creditId };
  if ("depositId" in command) return { list: "deposits", id: command.depositId };
  if ("requestId" in command) return { list: "depositRequests", id: command.requestId };
  if ("billId" in command) return { list: "bills", id: command.billId };
  if ("invoiceId" in command) return { list: "invoices", id: command.invoiceId };
  if ("lineId" in command) return { list: "bankLines", id: command.lineId };
  return null;
}

export interface Applied {
  readonly books: Books;
  readonly outcome: Outcome;
}

export interface Context {
  readonly actorId: string;
  readonly now: string;
}

const replace = <T extends { readonly id: string }>(items: readonly T[], next: T): readonly T[] =>
  items.map((item) => (item.id === next.id ? next : item));

const withProposal = (books: Books, proposal: Proposal): Books => ({
  ...books,
  proposals: replace(books.proposals, proposal),
});

function pendingProposal(books: Books, id: string, revision: number): Result<Proposal> {
  const proposal = findById(books.proposals, id);
  if (!proposal) return fail("not_found", "This proposal no longer exists.");
  if (proposal.status !== "PENDING") return fail("already_decided", "Someone already decided this one.");
  if (proposal.revision !== revision) return fail("stale", "This changed while you were looking. Review it again.");
  return ok(proposal);
}

const sameTerms = (a: ProposalTerms, b: ProposalTerms): boolean =>
  sameCharge(a, b) && a.postingDate === b.postingDate && a.dueDate === b.dueDate;

/** Posts the bill's entry and records the bill. Shared by a person's approval and the automatic tier. */
export function postBill(books: Books, proposal: Proposal, context: Context): Result<{ books: Books; bill: Bill; entry: JournalEntry }> {
  const billId = `bill-${proposal.id}-r${proposal.revision}`;
  const posted = post(
    books,
    {
      postingDate: proposal.postingDate,
      source: { type: "BILL", id: billId },
      description: `${vendorName(books, proposal.vendorId)}, bill ${proposal.billNumber}`,
      lines: billLines(proposal),
      actorId: context.actorId,
      idempotencyKey: billId,
    },
    context.now,
  );
  if (!posted.ok) return posted;
  const { ledger, entry } = posted.value;
  const bill: Bill = {
    id: billId,
    vendorId: proposal.vendorId,
    number: proposal.billNumber,
    billDate: proposal.billDate,
    dueDate: proposal.dueDate,
    amount: proposal.amount,
    paid: ZERO,
    account: proposal.account,
    ...(proposal.split ? { split: proposal.split } : {}),
    voided: false,
    entryId: entry.id,
    proposalId: proposal.id,
    revision: 1,
  };
  return ok({ books: { ...books, ...ledger, bills: [...books.bills, bill] }, bill, entry });
}

interface Became {
  readonly books: Books;
  readonly entry: JournalEntry;
  readonly as: { readonly billId: string } | { readonly creditId: string };
}

/** Posts what a proposal is for. */
function postProposal(books: Books, proposal: Proposal, context: Context): Result<Became> {
  if (!isCredit(proposal)) {
    const posted = postBill(books, proposal, context);
    return posted.ok ? ok({ books: posted.value.books, entry: posted.value.entry, as: { billId: posted.value.bill.id } }) : posted;
  }
  const { vendorId, billNumber: number, billDate: on, amount, account, split, postingDate, summary: reason } = proposal;
  const id = `credit-${proposal.id}-r${proposal.revision}`;
  const posted = postCredit(books, { id, vendorId, number, on, amount, account, ...(split ? { split } : {}), postingDate, reason, proposalId: proposal.id }, context);
  return posted.ok ? ok({ books: posted.value.books, entry: posted.value.entry, as: { creditId: id } }) : posted;
}

function approve(books: Books, command: Extract<Command, { type: "approve" }>, context: Context): Result<Applied> {
  const found = pendingProposal(books, command.proposalId, command.revision);
  if (!found.ok) return found;

  const terms = command.terms ?? found.value;
  const what = isCredit(found.value) ? "credit" : "bill";
  if (terms.amount <= 0) return fail("invalid_input", "The amount must be above zero.");
  if (terms.amount > MOST) return fail("invalid_input", `This is more than one ${what} can be for.`);
  const charge = settledCharge(books.accounts, terms, what);
  if (!charge.ok) return charge;
  if (terms.postingDate > dateOf(context.now)) return fail("invalid_input", `A ${what} cannot be posted in the future.`);
  const { postingDate, dueDate } = terms;
  const edited = !sameTerms(found.value, { ...charge.value, postingDate, dueDate });
  const { split: _split, ...rest } = found.value;
  const proposal: Proposal = {
    ...rest,
    ...charge.value,
    postingDate,
    dueDate,
    // An earlier approval was given for other terms, so it does not carry over.
    approvals: edited ? [] : found.value.approvals,
    revision: found.value.revision + 1,
    ...(command.bankVerified && bankChangeOf(books, found.value) ? { bankVerifiedBy: context.actorId } : {}),
  };

  for (const stop of findStops(books, proposal)) {
    if (stop.kind === "duplicate") return fail("duplicate_bill", `Bill ${stop.bill.number} is already in the books.`);
    if (stop.kind === "duplicate_credit") return fail("duplicate_bill", `Credit ${stop.credit.number} is already in the books.`);
    if (stop.kind === "bank") return fail("bank_unverified", "Confirm the new bank details with the vendor first.");
    if (stop.kind === "period") return fail("period_closed", "The posting date is in a closed period.");
  }
  if (proposal.approvals.some((approval) => approval.by === context.actorId)) {
    return fail("same_approver", "You already approved this. It needs a second person.");
  }

  const approvals = [...proposal.approvals, { by: context.actorId, at: context.now }];
  const waiting: Proposal = { ...proposal, approvals };
  if (approvals.length < (whySecondPerson(books, waiting) ? 2 : 1)) {
    return ok({ books: withProposal(books, waiting), outcome: { kind: "awaiting_second", proposal: waiting } });
  }

  const posted = postProposal(books, proposal, context);
  if (!posted.ok) return posted;
  const decided: Proposal = {
    ...proposal,
    approvals,
    status: "APPROVED",
    decidedAt: context.now,
    ...posted.value.as,
  };
  return ok({
    books: { ...withProposal(posted.value.books, decided), vendors: withBankOf(books, proposal) },
    outcome: { kind: "posted", proposal: decided, entry: posted.value.entry },
  });
}

/** The vendors, with the bank details this bill was approved with. */
function withBankOf(books: Books, proposal: Proposal): readonly Vendor[] {
  const change = bankChangeOf(books, proposal);
  const vendor = findById(books.vendors, proposal.vendorId);
  if (!change || !vendor) return books.vendors;
  return replace(books.vendors, { ...vendor, bankLast4: change.to, bankChanges: [...vendor.bankChanges.filter(({ proposalId }) => proposalId !== proposal.id), { from: change.from, proposalId: proposal.id }] });
}

/** The vendors as if this bill had never changed any bank details: a later change then started from what was there before. */
function withoutBankOf(books: Books, { id, vendorId }: Proposal): readonly Vendor[] {
  const vendor = findById(books.vendors, vendorId);
  const standing = vendor?.bankChanges.filter((change) => !change.undone) ?? [];
  const index = standing.findIndex((change) => change.proposalId === id);
  const undone = standing[index];
  if (!vendor || !undone) return books.vendors;
  const past = [...vendor.bankChanges.filter((change) => change.undone), ...(undone.from === "" ? [{ ...undone, undone: true as const }] : [])];
  const left = standing.flatMap((change, at) => (at === index ? [] : [at === index + 1 ? { ...change, from: undone.from } : change]));
  const isLast = index === standing.length - 1;
  return replace(books.vendors, { ...vendor, bankLast4: isLast ? undone.from : vendor.bankLast4, bankChanges: [...past, ...left] });
}

function reject(books: Books, command: Extract<Command, { type: "reject" }>, context: Context): Result<Applied> {
  const found = pendingProposal(books, command.proposalId, command.revision);
  if (!found.ok) return found;
  const reason = command.reason.trim();
  if (!reason) return fail("invalid_input", "Say why, so the next person understands.");
  const proposal: Proposal = {
    ...found.value,
    status: "REJECTED",
    rejection: { by: context.actorId, at: context.now, reason },
    decidedAt: context.now,
    revision: found.value.revision + 1,
  };
  return ok({ books: withProposal(books, proposal), outcome: { kind: "rejected", proposal } });
}

const FROM_INVOICES: ReadonlySet<SourceType> = new Set(["INVOICE", "CUSTOMER_PAYMENT", "CREDIT_NOTE", "WRITE_OFF", "DEPOSIT"]);

type Removable = { readonly bill: Bill } | { readonly credit: VendorCredit };

/** What an entry brought into the books, if that can be reversed here, and otherwise why not. */
export function reversible(books: Books, entry: JournalEntry): Result<Removable> {
  if (FROM_INVOICES.has(entry.source.type)) return fail("not_reversible", "Correct this from its invoice.");
  if (entry.source.type === "SETTLEMENT" || entry.source.type === "BANK") return fail("not_reversible", "Undo this match under Bank.");
  if (entry.source.type === "OPENING") return fail("not_reversible", "Opening balances are taken back as a whole, under Settings.");
  if (entry.source.type === "BILL_PAYMENT") return fail("not_reversible", "Take this payment back from its bill.");
  if (entry.source.type === "SWEEP") return fail("not_reversible", "This is taken back when Plaid says that the money did not move.");
  if (entry.source.type === "MOVEMENT") return fail("not_reversible", "Take this back under Bank.");
  if (entry.source.type !== "BILL" && entry.source.type !== "VENDOR_CREDIT") return fail("not_reversible", "Only vendor bills are reversed here.");
  if (findReversal(books.journal, entry.id)) return fail("not_reversible", "This entry was already reversed.");
  if (entry.source.type === "VENDOR_CREDIT") {
    const credit = removableCredit(books, entry.source.id);
    return credit.ok ? ok({ credit: credit.value }) : credit;
  }
  const bill = findById(books.bills, entry.source.id);
  if (!bill) return fail("not_found", "The bill behind this entry is missing.");
  const reserved = reservedIn(books, bill.id);
  if (reserved) return fail("not_reversible", whyReserved(reserved));
  if (bill.paid > 0) return fail("not_reversible", "This bill has been paid. Take the payment back first.");
  if (bill.credited) return fail("not_reversible", "A credit is used on this bill. Take that back first.");
  return ok({ bill });
}

function reverseEntry(books: Books, entry: JournalEntry, context: Context): Result<{ books: Books; reversal: JournalEntry }> {
  const found = reversible(books, entry);
  if (!found.ok) return found;
  const posted = post(
    books,
    {
      postingDate: dateOf(context.now),
      source: { type: "REVERSAL", id: entry.source.id },
      description: `Reversal of ${entry.description}`,
      lines: reversedLines(entry.lines),
      actorId: context.actorId,
      idempotencyKey: `reverse-${entry.id}`,
      reversesId: entry.id,
    },
    context.now,
  );
  if (!posted.ok) return posted;
  const after: Books = { ...books, ...posted.value.ledger };
  const removed = found.value;
  const next: Books =
    "bill" in removed
      ? { ...after, bills: replace(books.bills, { ...removed.bill, voided: true, revision: removed.bill.revision + 1 }) }
      : { ...after, vendorCredits: replace(books.vendorCredits, { ...removed.credit, voided: true, revision: removed.credit.revision + 1 }) };
  return ok({ books: next, reversal: posted.value.entry });
}

/** Back to the queue as it arrived, minus who decided what. The journal keeps the full story. */
function reopen(books: Books, proposal: Proposal): { readonly books: Books; readonly proposal: Proposal } {
  const { bankVerifiedBy: _bankVerifiedBy, rejection: _rejection, decidedAt: _decidedAt, billId: _billId, creditId: _creditId, ...rest } = proposal;
  const reopened: Proposal = { ...rest, status: "PENDING", approvals: [], revision: proposal.revision + 1 };
  return { books: { ...withProposal(books, reopened), vendors: withoutBankOf(books, proposal) }, proposal: reopened };
}

function undo(books: Books, command: Extract<Command, { type: "undo" }>, context: Context): Result<Applied> {
  const proposal = findById(books.proposals, command.proposalId);
  if (!proposal) return fail("not_found", "This proposal no longer exists.");
  if (proposal.revision !== command.revision) return fail("stale", "This changed since, so it cannot be undone.");

  if (proposal.status === "PENDING") {
    if (!proposal.approvals.some((approval) => approval.by === context.actorId)) {
      return fail("already_decided", "There is nothing of yours to undo here.");
    }
    const approvals = proposal.approvals.filter((approval) => approval.by !== context.actorId);
    const { bankVerifiedBy, ...rest } = proposal;
    // What they said about the bank details goes with it.
    const verified = bankVerifiedBy && bankVerifiedBy !== context.actorId ? { bankVerifiedBy } : {};
    const next: Proposal = { ...rest, ...verified, approvals, revision: proposal.revision + 1 };
    return ok({ books: withProposal(books, next), outcome: { kind: "reopened", proposal: next } });
  }

  if (proposal.status === "REJECTED") {
    const reopened = reopen(books, proposal);
    return ok({ books: reopened.books, outcome: { kind: "reopened", proposal: reopened.proposal } });
  }
  const became = findById(books.bills, proposal.billId ?? "") ?? findById(books.vendorCredits, proposal.creditId ?? "");
  const entry = became && findById(books.journal, became.entryId);
  if (!entry) return fail("not_found", "The entry behind this proposal is missing.");
  const reversed = reverseEntry(books, entry, context);
  if (!reversed.ok) return reversed;
  const reopened = reopen(reversed.value.books, proposal);
  return ok({
    books: reopened.books,
    outcome: { kind: "reopened", proposal: reopened.proposal, reversal: reversed.value.reversal },
  });
}

function reverse(books: Books, command: Extract<Command, { type: "reverse" }>, context: Context): Result<Applied> {
  const entry = findById(books.journal, command.entryId);
  if (!entry) return fail("not_found", "This entry does not exist.");
  const reversed = reverseEntry(books, entry, context);
  if (!reversed.ok) return reversed;
  const proposal = books.proposals.find(({ billId, creditId }) => (billId ?? creditId) === entry.source.id);
  const next = proposal ? reopen(reversed.value.books, proposal).books : reversed.value.books;
  return ok({ books: next, outcome: { kind: "reversed", reversal: reversed.value.reversal } });
}

/** The one way books change. The browser runs it to show a result at once; whoever keeps the books runs it for real. */
export function applyCommand(books: Books, command: Command, context: Context): Result<Applied> {
  switch (command.type) {
    case "approve":
      return approve(books, command, context);
    case "reject":
      return reject(books, command, context);
    case "undo":
      return undo(books, command, context);
    case "reverse":
      return reverse(books, command, context);
    case "change_policy":
    case "add_customer":
    case "change_customer":
    case "change_letterhead":
    case "change_logo":
      return applyCompanyCommand(books, command, context);
    case "add_account":
    case "change_account":
    case "remove_account":
      return applyAccountCommand(books, command, context);
    case "lock_month":
      return lockMonth(books, command, context);
    case "match_bank_line":
    case "unmatch_bank_line":
      return applyBankCommand(books, command, context);
    case "post_movement":
    case "reopen_movement":
      return applyMovementCommand(books, command, context);
    case "record_bill_payment":
    case "reverse_bill_payment":
      return applyBillCommand(books, command, context);
    case "add_vendor":
    case "change_vendor":
    case "change_vendor_tax":
    case "mark_card_payment":
      return applyVendorCommand(books, command);
    case "save_repeating":
    case "pause_repeating":
    case "resume_repeating":
    case "stop_repeating":
      return applyRepeatingCommand(books, command, context);
    case "request_deposit":
    case "withdraw_deposit_request":
      return applyRequestCommand(books, command, context);
    case "use_deposit":
    case "take_back_deposit_use":
      return applyDepositCommand(books, command, context);
    case "record_vendor_credit":
    case "use_vendor_credit":
    case "take_back_credit_use":
      return applyVendorCreditCommand(books, command, context);
    case "prepare_payments":
    case "release_payments":
    case "cancel_payments":
    case "confirm_file":
      return applyPaymentCommand(books, command, context);
    default:
      return applyInvoiceCommand(books, command, context);
  }
}
