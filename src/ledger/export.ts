import { ACCOUNTS, type AccountCode, accountOf } from "./accounts";
import type { IsoDate } from "./calendar";
import { type Cents, ZERO, add, subtract, sumBy } from "./money";
import type { SpanTotals } from "./statements";

/** Accounts a year's result is made of. The others stand in the balance sheet. */
export const isResult = (code: AccountCode): boolean => ["Revenue", "Expense"].includes(accountOf(code).category);

const RESULTS = ACCOUNTS.map(({ code }) => code).filter(isResult);

interface Days {
  readonly from: IsoDate;
  readonly to: IsoDate;
}

/** The days to add up for `startingBalances`: the first one of the month, and New Year's Day of its year. January is its own. */
export function daysBefore(firstDay: IsoDate): { readonly month: Days; readonly year?: Days } {
  const newYear = `${firstDay.slice(0, 4)}-01-01` as IsoDate;
  return { month: { from: firstDay, to: firstDay }, ...(newYear < firstDay ? { year: { from: newYear, to: newYear } } : {}) };
}

/**
 * What other software has to hold on the evening before the first month, debits less credits, so that both agree afterwards.
 * There a year's result moves into retained earnings when the year ends. Here no entry ever does that, so it is worked out.
 * Opening balances count as brought along to their day, and what they say about results belongs to the year they are in.
 */
export function startingBalances(month: SpanTotals, year?: SpanTotals): Readonly<Record<AccountCode, Cents>> {
  const before = (code: AccountCode): Cents => month.brought[code] ?? ZERO;
  const thisYear = (code: AccountCode): Cents => (year ? subtract(before(code), year.brought[code] ?? ZERO) : ZERO);
  const earlier = subtract(sumBy(RESULTS, before), sumBy(RESULTS, thisYear));
  const balance = (code: AccountCode): Cents => (isResult(code) ? thisYear(code) : code === "3020" ? add(before(code), earlier) : before(code));
  return Object.fromEntries(ACCOUNTS.map(({ code }) => [code, balance(code)])) as Record<AccountCode, Cents>;
}
