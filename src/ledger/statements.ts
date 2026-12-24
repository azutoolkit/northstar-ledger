import { ACCOUNTS, type AccountCategory, type AccountCode, accountOf } from "./accounts";
import type { IsoDate } from "./calendar";
import { type JournalEntry, openingIds } from "./journal";
import { type Cents, ZERO, add, subtract, sumBy } from "./money";

type Totals = Readonly<Partial<Record<AccountCode, Cents>>>;

/** What went through every account in a span of days: debits less credits. The three statements are made of this. */
export interface SpanTotals {
  readonly from: IsoDate;
  readonly to: IsoDate;
  /** What was there on the first morning. Opening balances always count as this, whatever day they were posted on. */
  readonly brought: Totals;
  readonly moved: Totals;
  /** Revenue and expenses from before the year of `to`, or from the books kept before. No entry ever closes a year here. */
  readonly earlier: Cents;
}

const isResult = (code: AccountCode): boolean => ["Revenue", "Expense"].includes(accountOf(code).category);

export function totalsOf(journal: readonly JournalEntry[], from: IsoDate, to: IsoDate): SpanTotals {
  const opening = openingIds(journal);
  const brought: Partial<Record<AccountCode, Cents>> = {};
  const moved: Partial<Record<AccountCode, Cents>> = {};
  let earlier = ZERO;
  for (const { id, postingDate, lines } of journal) {
    if (postingDate > to) continue;
    const totals = postingDate < from || opening.has(id) ? brought : moved;
    const isEarlier = postingDate < `${to.slice(0, 4)}-01-01` || opening.has(id);
    for (const line of lines) {
      const net = subtract(line.debit, line.credit);
      totals[line.account] = add(totals[line.account] ?? ZERO, net);
      if (isEarlier && isResult(line.account)) earlier = add(earlier, net);
    }
  }
  return { from, to, brought, moved, earlier };
}

// --- The statements, as lists of lines that each know their own amount

export interface StatementLine {
  readonly label: string;
  /** Where its entries are. */
  readonly account?: AccountCode;
  readonly of: (totals: SpanTotals) => Cents;
}

export interface StatementPart {
  readonly title?: string;
  readonly lines: readonly StatementLine[];
  readonly total: StatementLine;
}

export interface Statement {
  readonly title: "Income statement" | "Balance sheet" | "Cash flow";
  readonly parts: readonly StatementPart[];
}

const negative = (amount: Cents): Cents => subtract(ZERO, amount);
const moved = (totals: SpanTotals, code: AccountCode): Cents => totals.moved[code] ?? ZERO;
const atEnd = (totals: SpanTotals, code: AccountCode): Cents => add(totals.brought[code] ?? ZERO, moved(totals, code));

const codesOf = (...categories: readonly AccountCategory[]): readonly AccountCode[] => ACCOUNTS.filter(({ category }) => categories.includes(category)).map(({ code }) => code);

type Measure = (totals: SpanTotals, code: AccountCode) => Cents;

const linesOf = (codes: readonly AccountCode[], measure: Measure, label = (name: string): string => name): readonly StatementLine[] =>
  codes.map((account) => ({ label: label(accountOf(account).name), account, of: (totals) => measure(totals, account) }));

const totalOf = (label: string, lines: readonly StatementLine[]): StatementLine => ({ label, of: (totals) => sumBy(lines, ({ of }) => of(totals)) });

const part = (title: string, total: string, lines: readonly StatementLine[]): StatementPart => ({ title, lines, total: totalOf(total, lines) });

const credited: Measure = (totals, code) => negative(moved(totals, code));

const REVENUE = part("Revenue", "Total revenue", linesOf(codesOf("Revenue"), credited));
const EXPENSES = part("Expenses", "Total expenses", linesOf(codesOf("Expense"), moved));

export const netIncome: StatementLine = { label: "Net income", of: (totals) => subtract(REVENUE.total.of(totals), EXPENSES.total.of(totals)) };

const INCOME: Statement = { title: "Income statement", parts: [REVENUE, EXPENSES, { lines: [], total: netIncome }] };

const ASSETS = part("Assets", "Total assets", linesOf(codesOf("Asset"), atEnd));
const LIABILITIES = part("Liabilities", "Total liabilities", linesOf(codesOf("Liability"), (totals, code) => negative(atEnd(totals, code))));

const earlierProfit: StatementLine = { label: "Earlier profit", of: ({ earlier }) => negative(earlier) };
const profitThisYear: StatementLine = {
  label: "Profit this year",
  of: (totals) => subtract(negative(sumBy(codesOf("Revenue", "Expense"), (code) => atEnd(totals, code))), earlierProfit.of(totals)),
};
const EQUITY = part("Equity", "Total equity", [...linesOf(codesOf("Equity"), (totals, code) => negative(atEnd(totals, code))), earlierProfit, profitThisYear]);

const BALANCE: Statement = {
  title: "Balance sheet",
  parts: [ASSETS, LIABILITIES, EQUITY, { lines: [], total: totalOf("Total liabilities and equity", [LIABILITIES.total, EQUITY.total]) }],
};

// Every entry balances, so what went through all other accounts is what went through Cash, the other way round.
const INVESTED: readonly AccountCode[] = ["1510"];
const FINANCED: readonly AccountCode[] = ["2500", "3010", "3020"];
const IN_OPERATIONS = codesOf("Asset", "Liability").filter((code) => code !== "1010" && !INVESTED.includes(code) && !FINANCED.includes(code));

const change = (name: string): string => `Change in ${name}`;
const FLOWS = [
  part("Operating activities", "Cash from operating activities", [netIncome, ...linesOf(IN_OPERATIONS, credited, change)]),
  part("Investing activities", "Cash from investing activities", linesOf(INVESTED, credited, change)),
  part("Financing activities", "Cash from financing activities", linesOf(FINANCED, credited, change)),
];
const cashAtStart: StatementLine = { label: "Cash at the start", account: "1010", of: ({ brought }) => brought["1010"] ?? ZERO };
const cashChange = totalOf("Change in cash", FLOWS.map(({ total }) => total));

const CASH: Statement = { title: "Cash flow", parts: [...FLOWS, { title: "Cash", lines: [cashAtStart, cashChange], total: totalOf("Cash at the end", [cashAtStart, cashChange]) }] };

export const STATEMENTS: readonly Statement[] = [INCOME, BALANCE, CASH];

/** What these books count as owned although some of it is used up by now. Profit is too high by that much. */
export const unusedUp = (totals: SpanTotals): Cents => sumBy(["1040", "1510", "1520"] as const, (code) => atEnd(totals, code));

export interface StatementRow {
  readonly label: string;
  readonly account?: AccountCode;
  readonly now: Cents;
  readonly before?: Cents;
}

export interface FilledPart {
  readonly title?: string;
  readonly rows: readonly StatementRow[];
  readonly total: StatementRow;
}

/** The amounts of a statement, beside those of the span before. An account nothing happened in is left out. */
export function fill(statement: Statement, now: SpanTotals, before?: SpanTotals): readonly FilledPart[] {
  const row = ({ label, account, of }: StatementLine): StatementRow => ({ label, now: of(now), ...(account ? { account } : {}), ...(before ? { before: of(before) } : {}) });
  return statement.parts
    .map(({ title, lines, total }) => ({ ...(title ? { title } : {}), rows: lines.map(row).filter((one) => one.now !== 0 || (one.before ?? 0) !== 0), total: row(total) }))
    .filter(({ title, rows }) => !title || rows.length > 0 || title === "Revenue" || title === "Expenses");
}

const amountText = (amount: Cents): string => (amount / 100).toFixed(2);

/** For a spreadsheet: one line for each amount, with plain numbers. */
export function statementsCsv(names: { readonly now: string; readonly before?: string }, now: SpanTotals, before?: SpanTotals): string {
  const quoted = (cell: string): string => `"${cell.replaceAll('"', '""')}"`;
  const head = ["Statement", "Part", "Account", "Line", names.now, ...(before ? [names.before ?? "Before"] : [])];
  const rows = STATEMENTS.flatMap((statement) =>
    fill(statement, now, before).flatMap(({ title = "", rows: lines, total }) =>
      [...lines, total].map((line) => [statement.title, title, line.account ?? "", line.label, amountText(line.now), ...(line.before === undefined ? [] : [amountText(line.before)])]),
    ),
  );
  return [head, ...rows].map((cells) => cells.map(quoted).join(",")).join("\r\n") + "\r\n";
}
