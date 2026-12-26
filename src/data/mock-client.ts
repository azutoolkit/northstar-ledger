import { type Aging, type AgingSide, agingOf } from "@/ledger/aging";
import { type CustomerStatement, statementOf } from "@/ledger/customer-statement";
import { type MonthActivity, activityOf } from "@/ledger/activity";
import type { Books, Slice } from "@/ledger/books";
import type { IsoDate } from "@/ledger/calendar";
import { type Outcome, applyCommand } from "@/ledger/commands";
import { type History, type HistoryPage, pageOf } from "@/ledger/history";
import { journalCsv } from "@/ledger/journal-csv";
import { searchBooks } from "@/ledger/search";
import { type SpanTotals, totalsOf } from "@/ledger/statements";
import { type VendorPayment, type VendorTotals, vendorPaymentsOf, vendorTotalsOf } from "@/ledger/vendor-tax";
import { type Ref, closureOf, workingSet } from "@/ledger/working-set";
import { Refused, type Request, type SampleClient, type StatementOf, Unreachable } from "./client";
import { NOW, TODAY } from "./clock";
import { sampleFile } from "./sample-file";
import { sampleBooks } from "./seed";

/** The number goes up when the shape of the books changes, so an older save is left alone instead of misread. */
export const STORAGE_KEY = "northstar:books:15";

interface Saved {
  readonly books: Books;
  readonly receipts: Readonly<Record<string, Outcome>>;
}

type Store = Pick<Storage, "getItem" | "setItem" | "removeItem">;

const LISTS = ["accounts", "people", "vendors", "vendorAccounts", "periods", "journal", "bills", "proposals", "customers", "invoices", "bankLines", "cardBatches", "billPayments", "sweeps", "ways", "paymentRuns", "payouts", "movements", "vendorCredits", "deposits", "depositRequests", "repeating"] as const;

const isRecord = (value: unknown): value is Record<string, unknown> => typeof value === "object" && value !== null;

/** Only this module writes the key, so its shape is checked far enough to tell a whole save from a broken one. */
function isSaved(value: unknown): value is Saved {
  if (!isRecord(value) || !isRecord(value.receipts) || !isRecord(value.books)) return false;
  const { books } = value;
  return isRecord(books.policy) && isRecord(books.letterhead) && isRecord(books.balances) && LISTS.every((list) => Array.isArray(books[list]));
}

export interface MockOptions {
  readonly store: Store;
  readonly latency: () => number;
  /** False makes every request fail, to see how the interface recovers. */
  readonly reachable: () => boolean;
}

/** Keeps the sample books in the browser, with the delays and failures of a real service. */
export class MockLedgerClient implements SampleClient {
  constructor(private readonly options: MockOptions) {}

  async load(): Promise<Books> {
    await this.arrive();
    return workingSet(this.read().books, NOW);
  }

  async page(_readerId: string, history: History, after?: string): Promise<HistoryPage> {
    await this.arrive();
    const page = pageOf(this.read().books, history, after);
    if (!page.ok) throw new Refused(page.error);
    return page.value;
  }

  async open(_readerId: string, { list, id }: Ref): Promise<Slice> {
    await this.arrive();
    return closureOf(this.read().books, { [list]: [id] });
  }

  async activity(): Promise<readonly MonthActivity[]> {
    await this.arrive();
    return activityOf(this.read().books.journal, TODAY);
  }

  async totals(_readerId: string, from: IsoDate, to: IsoDate): Promise<SpanTotals> {
    await this.arrive();
    return totalsOf(this.read().books.journal, from, to);
  }

  async aging(_readerId: string, side: AgingSide, on: IsoDate): Promise<Aging> {
    await this.arrive();
    return agingOf(this.read().books, side, on);
  }

  async customerStatement(_readerId: string, { customerId, from, to }: StatementOf): Promise<CustomerStatement> {
    await this.arrive();
    return statementOf(this.read().books, customerId, from, to, TODAY);
  }

  async vendorTotals(_readerId: string, year: number): Promise<VendorTotals> {
    await this.arrive();
    return vendorTotalsOf(this.read().books, year);
  }

  async vendorPayments(_readerId: string, vendorId: string, year: number): Promise<readonly VendorPayment[]> {
    await this.arrive();
    return vendorPaymentsOf(this.read().books, vendorId, year);
  }

  async journalFile(_readerId: string, from: IsoDate, to: IsoDate): Promise<string> {
    await this.arrive();
    return this.journal(from, to);
  }

  private journal(from: IsoDate, to: IsoDate): string {
    const { accounts, journal } = this.read().books;
    return journalCsv(accounts, journal, from, to);
  }

  async paymentFile(_readerId: string, runId: string): Promise<string> {
    await this.arrive();
    const file = sampleFile(this.read().books, runId);
    if (!file.ok) throw new Refused(file.error);
    return file.value;
  }

  async search(_readerId: string, text: string): Promise<Slice> {
    await this.arrive();
    return searchBooks(this.read().books, text);
  }

  async execute({ key, actorId, command }: Request): Promise<Outcome> {
    await this.arrive();
    const { books, receipts } = this.read();
    const earlier = receipts[key];
    if (earlier) return earlier;
    const applied = applyCommand(books, command, { actorId, now: NOW });
    if (!applied.ok) throw new Refused(applied.error);
    this.write({ books: applied.value.books, receipts: { ...receipts, [key]: applied.value.outcome } });
    return applied.value.outcome;
  }

  reset(): Promise<void> {
    this.options.store.removeItem(STORAGE_KEY);
    return Promise.resolve();
  }

  private read(): Saved {
    const text = this.options.store.getItem(STORAGE_KEY);
    if (text) {
      try {
        const saved: unknown = JSON.parse(text);
        if (isSaved(saved)) return saved;
      } catch {
        // A save that cannot be read is replaced by the sample below.
      }
    }
    return { books: sampleBooks(), receipts: {} };
  }

  private write(saved: Saved): void {
    this.options.store.setItem(STORAGE_KEY, JSON.stringify(saved));
  }

  private async arrive(): Promise<void> {
    await new Promise((resolve) => setTimeout(resolve, this.options.latency()));
    if (!this.options.reachable()) throw new Unreachable();
  }
}
