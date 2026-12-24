import { ACCOUNTS, type AccountCode, isControl } from "@/ledger/accounts";
import { type IsoDate, isIsoDate } from "@/ledger/calendar";
import { type JournalLine, totalCredit, totalDebit } from "@/ledger/journal";
import { type Cents, ZERO, cents, formatMoney, parseMoney, subtract } from "@/ledger/money";
import { type ListedDocument, type OpeningBalances, openingLines } from "@/ledger/opening";

/** An old invoice or bill as it is typed. */
export interface TypedDocument {
  readonly key: string;
  readonly party: string;
  readonly email: string;
  readonly number: string;
  readonly issued: string;
  readonly dueDate: string;
  readonly due: string;
}

export type DocumentKind = "invoices" | "bills";
export type DocumentErrors = Partial<Record<keyof Omit<TypedDocument, "key">, string>>;

export interface Typed {
  readonly start: string;
  readonly bank: string;
  readonly nextInvoice: string;
  readonly invoices: readonly TypedDocument[];
  readonly bills: readonly TypedDocument[];
  readonly balances: Readonly<Partial<Record<AccountCode, string>>>;
}

export interface Reading {
  readonly errors: {
    readonly bank?: string;
    readonly nextInvoice?: string;
    readonly invoices: ReadonlyMap<string, DocumentErrors>;
    readonly bills: ReadonlyMap<string, DocumentErrors>;
    readonly balances: Readonly<Partial<Record<AccountCode, string>>>;
  };
  /** The entry as far as the amounts can be read. */
  readonly lines: readonly JournalLine[];
  /** Debits less credits. */
  readonly difference: Cents;
  /** Everything, once all of it can be read. */
  readonly given: OpeningBalances | null;
}

/** Cash, Receivable and Payable come from the bank balance and the documents, and money on its way stays a document. */
export const TYPED_ACCOUNTS = ACCOUNTS.filter(({ code }) => !isControl(code));

export const blankDocument = (): TypedDocument => ({ key: crypto.randomUUID(), party: "", email: "", number: "", issued: "", dueDate: "", due: "" });

export const blank = (start: string, nextInvoice: number): Typed => ({ start, bank: "", nextInvoice: String(nextInvoice), invoices: [], bills: [], balances: {} });

export const documentFrom = (listed: ListedDocument): TypedDocument => ({
  ...blankDocument(),
  party: listed.party,
  email: listed.email ?? "",
  number: listed.number,
  issued: listed.issued ?? "",
  dueDate: listed.dueDate ?? "",
  due: typeof listed.due === "number" ? formatMoney(listed.due) : "",
});

/** "1,250.00", "-1,250.00" and "(1,250.00)". An empty field is zero. */
export function parseBalance(text: string): Cents | null {
  const plain = text.trim();
  if (!plain) return ZERO;
  const below = /^-(.+)$|^\((.+)\)$/.exec(plain);
  const size = parseMoney(below?.[1] ?? below?.[2] ?? plain);
  return size === null ? null : cents(below ? -size : size);
}

const AMOUNT = "Like 1,250.00";

function readDocument(typed: TypedDocument, start: IsoDate) {
  const { issued, dueDate } = typed;
  const due = parseMoney(typed.due);
  const errors: DocumentErrors = {
    ...(typed.party.trim() ? {} : { party: "Enter a name" }),
    ...(typed.number.trim() ? {} : { number: "Enter its number" }),
    ...(!isIsoDate(issued) ? { issued: "Enter a date" } : issued >= start ? { issued: "This is after the start" } : {}),
    ...(!isIsoDate(dueDate) ? { dueDate: "Enter a date" } : dueDate < issued ? { dueDate: "This is before its date" } : {}),
    ...(due ? {} : { due: AMOUNT }),
  };
  const isRead = Object.keys(errors).length === 0 && isIsoDate(issued) && isIsoDate(dueDate) && due;
  return { errors, due: due ?? ZERO, read: isRead ? { party: typed.party.trim(), number: typed.number.trim(), issued, dueDate, due } : null };
}

function readDocuments(typed: readonly TypedDocument[], start: IsoDate) {
  const rows = typed.map((document) => ({ document, ...readDocument(document, start) }));
  return {
    errors: new Map(rows.filter(({ read }) => !read).map(({ document, errors }) => [document.key, errors] as const)),
    amounts: rows.map(({ due }) => ({ due })),
    read: rows.flatMap(({ document, read }) => (read ? [{ ...read, email: document.email.trim() }] : [])),
  };
}

export function read(typed: Typed, start: IsoDate): Reading {
  const bank = parseBalance(typed.bank);
  const nextInvoice = /^\d{1,8}$/.test(typed.nextInvoice.trim()) ? Number(typed.nextInvoice) : 0;
  const invoices = readDocuments(typed.invoices, start);
  const bills = readDocuments(typed.bills, start);
  const accounts = TYPED_ACCOUNTS.map(({ code }) => ({ account: code, amount: parseBalance(typed.balances[code] ?? "") }));
  const balances = accounts.flatMap(({ account, amount }) => (amount ? [{ account, amount }] : []));
  const lines = openingLines({ bank: bank ?? ZERO, invoices: invoices.amounts, bills: bills.amounts, balances });

  const errors: Reading["errors"] = {
    ...(bank === null ? { bank: AMOUNT } : {}),
    ...(nextInvoice > 0 ? {} : { nextInvoice: "A whole number" }),
    invoices: invoices.errors,
    bills: bills.errors,
    balances: Object.fromEntries(accounts.filter(({ amount }) => amount === null).map(({ account }) => [account, AMOUNT])),
  };
  const isWrong = bank === null || nextInvoice === 0 || invoices.errors.size + bills.errors.size + Object.keys(errors.balances).length > 0;
  return {
    errors,
    lines,
    difference: subtract(totalDebit(lines), totalCredit(lines)),
    given: isWrong
      ? null
      : {
          start, bank, nextInvoice, balances,
          invoices: invoices.read.map(({ party, email, issued, ...rest }) => ({ ...rest, customer: party, issueDate: issued, ...(email ? { email } : {}) })),
          bills: bills.read.map(({ party, number, issued, dueDate, due }) => ({ vendor: party, number, billDate: issued, dueDate, due })),
        },
  };
}

/** Puts what is missing into Owner's Equity, where the rest of a balance sheet ends up. */
export function balanceWithEquity(typed: Typed, difference: Cents): Typed {
  const equity = cents((parseBalance(typed.balances["3010"] ?? "") ?? ZERO) + difference);
  return { ...typed, balances: { ...typed.balances, "3010": equity === ZERO ? "" : formatMoney(equity) } };
}
