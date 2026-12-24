import { groupQueue } from "@/features/queue/groups";
import { longDate, plural } from "@/features/shared/format";
import { unmatchedLines } from "@/ledger/bank";
import { type Books, amountDue, customerName, vendorName } from "@/ledger/books";
import { type IsoDate, monthName } from "@/ledger/calendar";
import { disagreements, monthToClose } from "@/ledger/closing";
import type { CashAhead } from "@/ledger/forecast";
import { invoiceDue } from "@/ledger/invoices";
import { formatMoney, sumBy } from "@/ledger/money";

export interface Concern {
  readonly title: string;
  readonly names: readonly string[];
  readonly href: string;
  /** Something is wrong, and not only unfinished. */
  readonly isStop?: boolean;
}

const unique = (names: readonly string[]): readonly string[] => [...new Set(names)];

/** What should not wait, the most serious first. Empty when all is well. */
export function concernsOf(books: Books, ahead: CashAhead, actorId: string, today: IsoDate): readonly Concern[] {
  const wrong = disagreements(books);
  const { stopped, yours, waiting } = groupQueue(books, actorId);
  const failed = books.documents.filter(({ status }) => status === "FAILED");
  const lines = unmatchedLines(books);
  const lateInvoices = books.invoices.filter((invoice) => invoiceDue(invoice) > 0 && invoice.dueDate < today);
  const lateBills = books.bills.filter((bill) => amountDue(bill) > 0 && bill.dueDate < today);
  const month = monthToClose(books.periods);
  const out = ahead.days.find(({ balance }) => balance < 0);
  const vendors = (items: typeof yours): readonly string[] => unique(items.map(({ proposal }) => vendorName(books, proposal.vendorId)));
  const concerns: readonly (Concern | false | undefined)[] = [
    wrong.length > 0 && { title: "The ledger and the documents disagree", names: wrong.map(({ account }) => account), href: "/close", isStop: true },
    out && { title: `Cash could run out on ${longDate(out.on)}`, names: ["If everybody pays on time and late invoices stay unpaid"], href: "/bills", isStop: true },
    stopped.length > 0 && { title: `${plural(stopped.length, "bill was", "bills were")} stopped`, names: vendors(stopped), href: "/", isStop: true },
    yours.length > 0 && { title: `${plural(yours.length, "bill waits", "bills wait")} for a decision`, names: vendors(yours), href: "/" },
    waiting.length > 0 && { title: `${plural(waiting.length, "bill waits", "bills wait")} for a second person`, names: vendors(waiting), href: "/" },
    failed.length > 0 && { title: `${plural(failed.length, "file", "files")} could not be read`, names: failed.map(({ name }) => name), href: "/" },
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
