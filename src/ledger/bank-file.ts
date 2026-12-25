import type { IsoDate } from "./calendar";
import type { Cents } from "./money";

export type AccountKind = "CHECKING" | "SAVINGS";

export interface BankAccount {
  readonly routing: string;
  readonly number: string;
  readonly kind: AccountKind;
}

/** What the company's bank tells it to write into its files. */
export interface BankFileSettings {
  readonly bankName: string;
  readonly routing: string;
  readonly originId: string;
  readonly companyId: string;
  readonly companyName: string;
  /** The company's own account, for a bank that wants the file to take the money out as well. */
  readonly balancedBy?: BankAccount;
}

export interface FilePayment {
  readonly holder: string;
  readonly account: BankAccount;
  /** A company gets another kind of batch than a person. */
  readonly business: boolean;
  readonly amount: Cents;
  readonly reference: string;
}

export interface BankFile {
  readonly settings: BankFileSettings;
  /** The number of the payment run. */
  readonly number: number;
  readonly createdOn: IsoDate;
  /** Hours and minutes, like "0930". */
  readonly createdAt: string;
  /** A letter that tells files of one day apart. */
  readonly modifier: string;
  readonly payOn: IsoDate;
  readonly payments: readonly FilePayment[];
}

const LINE = 94;
const LINES_IN_A_BLOCK = 10;
const WEIGHTS = [3, 7, 1, 3, 7, 1, 3, 7, 1] as const;

/** Nine digits whose last one checks the others. */
export function isRoutingNumber(text: string): boolean {
  if (!/^\d{9}$/.test(text) || text === "000000000") return false;
  return WEIGHTS.reduce((sum, weight, place) => sum + weight * Number(text[place]), 0) % 10 === 0;
}

export const isAccountNumber = (text: string): boolean => /^\d{4,17}$/.test(text);

/** Banks take plain capitals only. */
const plain = (text: string): string =>
  text.normalize("NFKD").replace(/\p{M}/gu, "").toUpperCase().replace(/[^A-Z0-9 .&/-]+/g, " ").replace(/ +/g, " ").trim();

const words = (text: string, width: number): string => plain(text).slice(0, width).padEnd(width);

/** Refuses what does not fit: a number that lost a digit is another number. */
function digits(value: number | string, width: number): string {
  const text = String(value);
  if (!/^\d+$/.test(text) || text.length > width) throw new RangeError(`${width} digits cannot hold this`);
  return text.padStart(width, "0");
}

const shortDate = (date: IsoDate): string => date.slice(2).replaceAll("-", "");

interface Entry {
  readonly line: string;
  readonly routing: string;
  readonly debit: number;
  readonly credit: number;
}

const CODES = { credit: { CHECKING: "22", SAVINGS: "32" }, debit: { CHECKING: "27", SAVINGS: "37" } } as const;

interface Totals {
  readonly entries: number;
  readonly hash: number;
  readonly debit: number;
  readonly credit: number;
}

const totalsOf = (entries: readonly Entry[]): Totals => ({
  entries: entries.length,
  hash: entries.reduce((sum, { routing }) => sum + Number(routing.slice(0, 8)), 0),
  debit: entries.reduce((sum, { debit }) => sum + debit, 0),
  credit: entries.reduce((sum, { credit }) => sum + credit, 0),
});

/** Only the last ten digits of the sum are kept. */
const hashed = (hash: number): string => digits(hash % 10_000_000_000, 10);

/** The file a bank takes payments from, in the format of NACHA: lines of 94 characters, in blocks of ten. */
export function writeBankFile({ settings, number, createdOn, createdAt, modifier, payOn, payments }: BankFile): string {
  const bank = settings.routing.slice(0, 8);
  const service = settings.balancedBy ? "200" : "220";
  const company = settings.companyId.padStart(10);
  let traced = 0;

  const entry = (way: "credit" | "debit", { routing, number: account, kind }: BankAccount, amount: number, reference: string, holder: string): Entry => ({
    line: ["6", CODES[way][kind], digits(routing, 9), account.padEnd(17), digits(amount, 10), words(reference, 15), words(holder, 22), "  ", "0", bank, digits(++traced, 7)].join(""),
    routing,
    debit: way === "debit" ? amount : 0,
    credit: way === "credit" ? amount : 0,
  });

  const batches = [true, false].flatMap((business) => {
    const paid = payments.filter((payment) => payment.business === business);
    return paid.length > 0 ? [{ code: business ? "CCD" : "PPD", paid }] : [];
  }).map(({ code, paid }, index) => {
    const entries = paid.map(({ account, amount, reference, holder }) => entry("credit", account, amount, reference, holder));
    if (settings.balancedBy) entries.push(entry("debit", settings.balancedBy, totalsOf(entries).credit, `RUN ${number}`, settings.companyName));
    const totals = totalsOf(entries);
    const place = digits(index + 1, 7);
    const lines = [
      ["5", service, words(settings.companyName, 16), words(`RUN ${number}`, 20), company, code, "PAYMENT".padEnd(10), shortDate(createdOn), shortDate(payOn), "   ", "1", bank, place].join(""),
      ...entries.map(({ line }) => line),
      ["8", service, digits(totals.entries, 6), hashed(totals.hash), digits(totals.debit, 12), digits(totals.credit, 12), company, " ".repeat(25), bank, place].join(""),
    ];
    return { lines, entries };
  });

  const totals = totalsOf(batches.flatMap(({ entries }) => entries));
  const body = batches.flatMap(({ lines }) => lines);
  const blocks = Math.ceil((body.length + 2) / LINES_IN_A_BLOCK);
  const file = [
    ["1", "01", settings.routing.padStart(10), settings.originId.padStart(10), shortDate(createdOn), createdAt, modifier, "094", "10", "1", words(settings.bankName, 23), words(settings.companyName, 23), words(String(number), 8)].join(""),
    ...body,
    ["9", digits(batches.length, 6), digits(blocks, 6), digits(totals.entries, 8), hashed(totals.hash), digits(totals.debit, 12), digits(totals.credit, 12), " ".repeat(39)].join(""),
  ];
  const filled = [...file, ...Array.from({ length: blocks * LINES_IN_A_BLOCK - file.length }, () => "9".repeat(LINE))];
  if (filled.some((line) => line.length !== LINE)) throw new RangeError("A line of the bank file has the wrong length");
  return filled.map((line) => `${line}\r\n`).join("");
}
