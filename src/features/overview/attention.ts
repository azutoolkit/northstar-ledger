import { CALLED } from "@/data/connections";
import type { SalesDocument } from "@/data/use-sales-documents";
import { groupQueue } from "@/features/queue/groups";
import { longDate, plural } from "@/features/shared/format";
import { sizeOf, takenBackLater, unmatchedLines } from "@/ledger/bank";
import { type Books, amountDue, customerName, findById, isCredit, vendorName } from "@/ledger/books";
import { type IsoDate, monthName } from "@/ledger/calendar";
import { disagreements, monthToClose } from "@/ledger/closing";
import type { CashAhead } from "@/ledger/forecast";
import { invoiceDue } from "@/ledger/invoices";
import { cents, formatMoney, sumBy } from "@/ledger/money";
import { type PaymentItem, type PaymentRun, reservedIn } from "@/ledger/payment-runs";
import { type Movement, type MovementKind, SERVICE_NAMES, undecidedMovements } from "@/ledger/payouts";

export interface Concern {
  readonly title: string;
  readonly names: readonly string[];
  readonly href: string;
  /** Something is wrong, and not only unfinished. */
  readonly isStop?: boolean;
}

const unique = (names: readonly string[]): readonly string[] => [...new Set(names)];

const MOVED: readonly { readonly kind: MovementKind; readonly one: string; readonly many: string }[] = [
  { kind: "DISPUTE", one: "disputed payment needs", many: "disputed payments need" },
  { kind: "REFUND", one: "refund needs", many: "refunds need" },
  { kind: "PAYMENT", one: "payment came without an open invoice and needs", many: "payments came without an open invoice and need" },
  { kind: "OTHER", one: "other amount at a payment service needs", many: "other amounts at a payment service need" },
];

/** What happened at Square or PayPal, and only a person can say what it was. */
function movedConcerns(books: Books): readonly Concern[] {
  const undecided = undecidedMovements(books);
  const about = ({ invoiceId, service }: Movement): string => {
    const invoice = books.invoices.find(({ id }) => id === invoiceId);
    return invoice ? customerName(books, invoice.customerId) : SERVICE_NAMES[service];
  };
  return MOVED.flatMap(({ kind, one, many }) => {
    const found = undecided.filter((movement) => movement.kind === kind);
    const [first] = found;
    if (!first) return [];
    return [{ title: `${plural(found.length, one, many)} an explanation`, names: unique(found.map(about)), href: found.length === 1 ? `/bank?movement=${first.id}` : "/bank" }];
  });
}

/** Money that was in the books already, and is gone again. Or a payment that never arrived. */
function takenBackConcerns(books: Books): readonly Concern[] {
  const found = takenBackLater(books);
  const [first] = found;
  if (!first) return [];
  const title = found.length === 1 ? `The bank took back ${formatMoney(sizeOf(first.line))}` : `The bank took back ${found.length} lines that were matched`;
  return [{ title, names: unique(found.map(({ taken }) => taken.description)), href: found.length === 1 ? `/bank?line=${first.line.id}` : "/bank", isStop: true }];
}

/** Entries the accounting software does not have, and what will keep them from it. */
function exportConcerns({ exportTrouble }: Books): readonly Concern[] {
  if (!exportTrouble) return [];
  const { service, refused, unmatched = 0, broken, endsOn } = exportTrouble;
  const name = CALLED[service];
  return [
    ...(broken ? [{ title: `${name} has to be connected again`, names: ["No entries go there until then"], href: "/settings/connections#accounting", isStop: true }] : []),
    ...(refused > 0 ? [{ title: `${name} refused ${plural(refused, "entry", "entries")}`, names: [], href: "/export", isStop: true }] : []),
    ...(unmatched > 0 ? [{ title: `${plural(unmatched, "entry waits", "entries wait")} for an account in ${name}`, names: ["Choose where our new account goes"], href: "/export" }] : []),
    ...(endsOn ? [{ title: `The certificate for ${name} ends on ${longDate(endsOn)}`, names: ["No entries go there after that"], href: "/settings/connections#accounting" }] : []),
  ];
}

/** Money that should have left and did not, or came back. A bill that is paid again is no concern any more. */
function paymentConcerns(books: Books, actorId: string, today: IsoDate): readonly Concern[] {
  const { paymentRuns, plaid, vendorAccounts } = books;
  const at = (runs: readonly PaymentRun[]): string => (runs.length === 1 && runs[0] ? `/payments?payment=${runs[0].id}` : "/payments");
  const called = (runs: readonly PaymentRun[]): readonly string[] => runs.map(({ number }) => `Payment ${number}`);
  const failed = (became: PaymentItem["status"]) => {
    const items = paymentRuns.flatMap((run) => run.items.filter(({ status, billId }) => {
      const bill = findById(books.bills, billId);
      return status === became && bill !== undefined && amountDue(bill) > 0 && !reservedIn(books, billId);
    }).map((item) => ({ run, item })));
    return { count: new Set(items.map(({ item }) => item.billId)).size, names: unique(items.map(({ item }) => vendorName(books, item.vendorId))), href: at([...new Set(items.map(({ run }) => run))]) };
  };
  const back = failed("RETURNED");
  const refused = failed("REFUSED");
  const stuck = paymentRuns.filter(({ trouble }) => trouble);
  const prepared = paymentRuns.filter(({ status, releases }) => status === "PREPARED" && !releases.some(({ by }) => by === actorId));
  const forgotten = paymentRuns.filter(({ way, status, payOn }) => way === "FILE" && status === "RELEASED" && payOn !== undefined && payOn <= today);
  const unconfirmed = vendorAccounts.filter(({ status }) => status === "WAITING");
  const concerns: readonly (Concern | false | undefined)[] = [
    stuck.length > 0 && { title: `${plural(stuck.length, "payment does", "payments do")} not go out`, names: called(stuck), href: at(stuck), isStop: true },
    back.count > 0 && { title: `${plural(back.count, "payment came", "payments came")} back`, names: back.names, href: back.href, isStop: true },
    refused.count > 0 && { title: `${plural(refused.count, "payment was", "payments were")} refused`, names: refused.names, href: refused.href, isStop: true },
    plaid?.difference !== undefined && { title: "Plaid and these books disagree", names: [`By ${formatMoney(cents(Math.abs(plaid.difference)))}`], href: "/payments", isStop: true },
    forgotten.length > 0 && { title: `${plural(forgotten.length, "bank file was", "bank files were")} not confirmed`, names: called(forgotten), href: at(forgotten) },
    prepared.length > 0 && { title: `${plural(prepared.length, "payment waits", "payments wait")} to be released`, names: called(prepared), href: at(prepared) },
    unconfirmed.length > 0 && { title: `Bank details of ${plural(unconfirmed.length, "vendor", "vendors")} wait to be confirmed`, names: unconfirmed.map(({ vendorId }) => vendorName(books, vendorId)), href: "/bills" },
  ];
  return concerns.filter((concern): concern is Concern => Boolean(concern));
}

/** Contracts and invoices somebody uploaded, and nobody has looked at yet. */
function fileConcerns(files: readonly SalesDocument[]): readonly Concern[] {
  const about = (found: readonly SalesDocument[], title: string): readonly Concern[] =>
    found.length > 0 ? [{ title, names: found.map(({ name }) => name), href: found.length === 1 && found[0]?.status === "READY" ? `/invoices?contract=${found[0].id}` : "/invoices" }] : [];
  const ready = files.filter(({ status, billed }) => status === "READY" && billed.length === 0);
  const failed = files.filter(({ status }) => status === "FAILED");
  return [
    ...about(ready, `${plural(ready.length, "file is", "files are")} ready to be billed`),
    ...about(failed, `${plural(failed.length, "contract", "contracts")} could not be read`),
  ];
}

/** Repeating invoices that could not go out by themselves, or not as they were set up. Each draft says why. */
function leftAsDrafts(books: Books): readonly Concern[] {
  const left = books.invoices.filter(({ state, repeatingId, note }) => state === "DRAFT" && repeatingId && note);
  const [first] = left;
  if (!first) return [];
  return [{
    title: plural(left.length, "repeating invoice was left as a draft", "repeating invoices were left as drafts"),
    names: left.length === 1 ? [customerName(books, first.customerId), first.note ?? ""] : unique(left.map(({ customerId }) => customerName(books, customerId))),
    href: left.length === 1 ? `/invoices?invoice=${first.id}` : "/invoices",
  }];
}

/** What should not wait, the most serious first. Empty when all is well. */
export function concernsOf(books: Books, ahead: CashAhead, actorId: string, today: IsoDate, files: readonly SalesDocument[] = []): readonly Concern[] {
  const wrong = disagreements(books);
  const { stopped, yours, waiting } = groupQueue(books, actorId);
  const failed = books.documents.filter(({ status }) => status === "FAILED");
  const lines = unmatchedLines(books);
  const lateInvoices = books.invoices.filter((invoice) => invoiceDue(invoice) > 0 && invoice.dueDate < today);
  const lateBills = books.bills.filter((bill) => amountDue(bill) > 0 && bill.dueDate < today);
  const month = monthToClose(books.periods);
  const out = ahead.days.find(({ balance }) => balance < 0);
  const vendors = (items: typeof yours): readonly string[] => unique(items.map(({ proposal }) => vendorName(books, proposal.vendorId)));
  const counted = (items: typeof yours, one: string, many: string): string => {
    const credits = items.filter(({ proposal }) => isCredit(proposal)).length;
    const [thing, things] = credits === 0 ? ["bill", "bills"] : credits === items.length ? ["credit", "credits"] : ["bill or credit", "bills and credits"];
    return plural(items.length, `${thing} ${one}`, `${things} ${many}`);
  };
  const payments = paymentConcerns(books, actorId, today);
  const concerns: readonly (Concern | false | undefined)[] = [
    wrong.length > 0 && { title: "The ledger and the documents disagree", names: wrong.map(({ account }) => account), href: "/close", isStop: true },
    out && { title: `Cash could run out on ${longDate(out.on)}`, names: ["If everybody pays on time and late invoices stay unpaid"], href: "/bills", isStop: true },
    ...takenBackConcerns(books),
    ...exportConcerns(books),
    ...payments.filter(({ isStop }) => isStop),
    stopped.length > 0 && { title: `${counted(stopped, "was", "were")} stopped`, names: vendors(stopped), href: "/", isStop: true },
    yours.length > 0 && { title: `${counted(yours, "waits", "wait")} for a decision`, names: vendors(yours), href: "/" },
    waiting.length > 0 && { title: `${counted(waiting, "waits", "wait")} for a second person`, names: vendors(waiting), href: "/" },
    failed.length > 0 && { title: `${plural(failed.length, "file", "files")} could not be read`, names: failed.map(({ name }) => name), href: "/" },
    ...payments.filter(({ isStop }) => !isStop),
    ...fileConcerns(files),
    ...movedConcerns(books),
    ...leftAsDrafts(books),
    lateInvoices.length > 0 && {
      title: `${plural(lateInvoices.length, "invoice is", "invoices are")} late, ${formatMoney(sumBy(lateInvoices, invoiceDue))}`,
      names: unique(lateInvoices.map(({ customerId }) => customerName(books, customerId))), href: "/invoices",
    },
    lateBills.length > 0 && {
      title: `${plural(lateBills.length, "bill is", "bills are")} late, ${formatMoney(sumBy(lateBills, amountDue))}`,
      names: unique(lateBills.map(({ vendorId }) => vendorName(books, vendorId))), href: "/bills",
    },
    lines.length > 0 && { title: `${plural(lines.length, "bank line is", "bank lines are")} not matched`, names: lines.map(({ description }) => description), href: "/bank" },
    month && month.end < today && { title: `${monthName(month.start)} is over and not locked`, names: [], href: "/close" },
  ];
  return concerns.filter((concern): concern is Concern => Boolean(concern));
}
