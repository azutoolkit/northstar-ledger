import { type Account, type AccountCategory, type AccountCode, type Chart, categoryOf, isResult } from "./accounts";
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

type Measure = (totals: SpanTotals, code: AccountCode) => Cents;

const linesOf = (accounts: Chart, measure: Measure, label = (name: string): string => name): readonly StatementLine[] =>
  accounts.map(({ code, name }) => ({ label: label(name), account: code, of: (totals) => measure(totals, code) }));

const totalOf = (label: string, lines: readonly StatementLine[]): StatementLine => ({ label, of: (totals) => sumBy(lines, ({ of }) => of(totals)) });

const part = (title: string, total: string, lines: readonly StatementLine[]): StatementPart => ({ title, lines, total: totalOf(total, lines) });

const credited: Measure = (totals, code) => negative(moved(totals, code));
const owed: Measure = (totals, code) => negative(atEnd(totals, code));
const change = (name: string): string => `Change in ${name}`;

const resultIn = (net: SpanTotals["brought"]): Cents => negative(sumBy(Object.entries(net) as [AccountCode, Cents][], ([code, amount]) => (isResult(code) ? amount : ZERO)));

export const netIncome: StatementLine = { label: "Net income", of: (totals) => resultIn(totals.moved) };
const earlierProfit: StatementLine = { label: "Earlier profit", of: ({ earlier }) => negative(earlier) };
const profitThisYear: StatementLine = { label: "Profit this year", of: (totals) => subtract(add(resultIn(totals.brought), resultIn(totals.moved)), earlierProfit.of(totals)) };

/** The three statements of a company, over all its accounts. A retired one still has its past. */
export function statementsOf(accounts: Chart): readonly Statement[] {
  const of = (...categories: readonly AccountCategory[]): Chart => accounts.filter(({ code }) => categories.includes(categoryOf(code)));

  const income: Statement = {
    title: "Income statement",
    parts: [part("Revenue", "Total revenue", linesOf(of("Revenue"), credited)), part("Expenses", "Total expenses", linesOf(of("Expense"), moved)), { lines: [], total: netIncome }],
  };

  const liabilities = part("Liabilities", "Total liabilities", linesOf(of("Liability"), owed));
  const equity = part("Equity", "Total equity", [...linesOf(of("Equity"), owed), earlierProfit, profitThisYear]);
  const balance: Statement = {
    title: "Balance sheet",
    parts: [part("Assets", "Total assets", linesOf(of("Asset"), atEnd)), liabilities, equity, { lines: [], total: totalOf("Total liabilities and equity", [liabilities.total, equity.total]) }],
  };

  // Every entry balances, so what went through all other accounts is what went through Cash, the other way round.
  const financed = ({ code, purpose }: Account): boolean => purpose === "LOAN" || categoryOf(code) === "Equity";
  const standing = of("Asset", "Liability", "Equity").filter(({ code }) => code !== "1010");
  const flows = [
    part("Operating activities", "Cash from operating activities", [netIncome, ...linesOf(standing.filter((account) => !account.purpose && !financed(account)), credited, change)]),
    part("Investing activities", "Cash from investing activities", linesOf(standing.filter(({ purpose }) => purpose === "LASTING"), credited, change)),
    part("Financing activities", "Cash from financing activities", linesOf(standing.filter(financed), credited, change)),
  ];
  const cashAtStart: StatementLine = { label: "Cash at the start", account: "1010", of: ({ brought }) => brought["1010"] ?? ZERO };
  const cashChange = totalOf("Change in cash", flows.map(({ total }) => total));
  const cash: Statement = { title: "Cash flow", parts: [...flows, { title: "Cash", lines: [cashAtStart, cashChange], total: totalOf("Cash at the end", [cashAtStart, cashChange]) }] };

  return [income, balance, cash];
}

/** What these books count as owned although some of it is used up by now. Profit is too high by that much. */
export const unusedUp = (accounts: Chart, totals: SpanTotals): Cents =>
  sumBy(accounts.filter(({ code, purpose }) => purpose === "LASTING" || code === "1040" || code === "1520"), ({ code }) => atEnd(totals, code));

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
export function statementsCsv(accounts: Chart, names: { readonly now: string; readonly before?: string }, now: SpanTotals, before?: SpanTotals): string {
  const quoted = (cell: string): string => `"${cell.replaceAll('"', '""')}"`;
  const head = ["Statement", "Part", "Account", "Line", names.now, ...(before ? [names.before ?? "Before"] : [])];
  const rows = statementsOf(accounts).flatMap((statement) =>
    fill(statement, now, before).flatMap(({ title = "", rows: lines, total }) =>
      [...lines, total].map((line) => [statement.title, title, line.account ?? "", line.label, amountText(line.now), ...(line.before === undefined ? [] : [amountText(line.before)])]),
    ),
  );
  return [head, ...rows].map((cells) => cells.map(quoted).join(",")).join("\r\n") + "\r\n";
}
