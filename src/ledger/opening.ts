import { type AccountCode, isDebitNormal } from "./accounts";
import type { IsoDate } from "./calendar";
import { type JournalEntry, type JournalLine, credit, debit } from "./journal";
import { type Cents, ZERO, cents, sumBy } from "./money";

export interface OpeningInvoice {
  readonly customer: string;
  readonly email?: string;
  readonly number: string;
  readonly issueDate: IsoDate;
  readonly dueDate: IsoDate;
  /** What is still owed of it. */
  readonly due: Cents;
}

export interface OpeningBill {
  readonly vendor: string;
  readonly number: string;
  readonly billDate: IsoDate;
  readonly dueDate: IsoDate;
  readonly due: Cents;
}

/** What a company brings along from the books it kept before, as it was at the start of the first day. */
export interface OpeningBalances {
  readonly start: IsoDate;
  readonly bank: Cents;
  readonly invoices: readonly OpeningInvoice[];
  readonly bills: readonly OpeningBill[];
  /** On each account's normal side. Below zero is on the other one. */
  readonly balances: readonly { readonly account: AccountCode; readonly amount: Cents }[];
  readonly nextInvoice: number;
}

/** What the server says about them. It has the last word on everything here. */
export interface OpeningState {
  readonly entry?: JournalEntry | null;
  /** Why they can no longer be taken back. */
  readonly kept?: string | null;
  /** The first days the books may start with, the newest first. */
  readonly months: readonly IsoDate[];
  readonly nextInvoice: number;
}

/** A row of a list from the old books, as far as it could be read. */
export interface ListedDocument {
  readonly party: string;
  readonly email?: string | null;
  readonly number: string;
  readonly issued?: IsoDate | null;
  readonly dueDate?: IsoDate | null;
  readonly due?: Cents | null;
}

/** On the account's normal side, or on the other one below zero. */
export function normalLine(account: AccountCode, amount: Cents): JournalLine {
  const size = cents(Math.abs(amount));
  return isDebitNormal(account) === amount > 0 ? debit(account, size) : credit(account, size);
}

/** The one entry they are posted with. */
export function openingLines({ bank, invoices, bills, balances }: Pick<OpeningBalances, "bank" | "balances"> & {
  readonly invoices: readonly { readonly due: Cents }[];
  readonly bills: readonly { readonly due: Cents }[];
}): readonly JournalLine[] {
  const amounts: readonly { readonly account: AccountCode; readonly amount: Cents }[] = [
    { account: "1010", amount: bank },
    { account: "1020", amount: sumBy(invoices, ({ due }) => due) },
    { account: "2010", amount: sumBy(bills, ({ due }) => due) },
    ...balances,
  ];
  return amounts.filter(({ amount }) => amount !== ZERO).map(({ account, amount }) => normalLine(account, amount));
}
