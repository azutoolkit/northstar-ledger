import { ACCOUNTS, type AccountCode, accountOf } from "./accounts";
import { type IsoDate, addDays } from "./calendar";
import { type Cents, ZERO, add, subtract, sumBy } from "./money";
import type { SpanTotals } from "./statements";

/** Accounts a year's result is made of. The others stand in the balance sheet. */
export const isResult = (code: AccountCode): boolean => ["Revenue", "Expense"].includes(accountOf(code).category);

const RESULTS = ACCOUNTS.map(({ code }) => code).filter(isResult);

/** The days to add up for `startingBalances`: the first month, and the part of its year before it, which January has not. */
export function daysBefore(firstDay: IsoDate): { readonly month: { readonly from: IsoDate; readonly to: IsoDate }; readonly year?: { readonly from: IsoDate; readonly to: IsoDate } } {
  const newYear = `${firstDay.slice(0, 4)}-01-01` as IsoDate;
  return { month: { from: firstDay, to: firstDay }, ...(newYear < firstDay ? { year: { from: newYear, to: addDays(firstDay, -1) } } : {}) };
}

/**
 * What other software has to hold on the evening before the first month, debits less credits, so that both agree afterwards.
 * There a year's result moves into retained earnings when the year ends. Here no entry ever does that, so it is worked out.
 */
export function startingBalances(month: SpanTotals, year?: SpanTotals): Readonly<Record<AccountCode, Cents>> {
  const thisYear = (code: AccountCode): Cents => year?.moved[code] ?? ZERO;
  const before = (code: AccountCode): Cents => month.brought[code] ?? ZERO;
  const earlier = subtract(sumBy(RESULTS, before), sumBy(RESULTS, thisYear));
  const balance = (code: AccountCode): Cents => (isResult(code) ? thisYear(code) : code === "3020" ? add(before(code), earlier) : before(code));
  return Object.fromEntries(ACCOUNTS.map(({ code }) => [code, balance(code)])) as Record<AccountCode, Cents>;
}
