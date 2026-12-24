import { type AccountCode, accountOf } from "./accounts";
import { type IsoDate, monthStart } from "./calendar";
import { type JournalEntry, openingIds } from "./journal";
import { type Cents, ZERO, add, subtract, sumBy } from "./money";

/** What went through each revenue and expense account in one month: debits less credits. */
export interface MonthActivity {
  readonly start: IsoDate;
  readonly net: Readonly<Partial<Record<AccountCode, Cents>>>;
}

const MONTHS = 6;

const isResult = (code: AccountCode): boolean => ["Revenue", "Expense"].includes(accountOf(code).category);

/** This month and those before it, the oldest first. A month without entries is there too. Opening balances were earned elsewhere. */
export function activityOf(journal: readonly JournalEntry[], today: IsoDate): readonly MonthActivity[] {
  const opening = openingIds(journal);
  return Array.from({ length: MONTHS }, (_, index) => {
    const start = monthStart(today, MONTHS - 1 - index);
    const net: Partial<Record<AccountCode, Cents>> = {};
    for (const { id, postingDate, lines } of journal) {
      if (monthStart(postingDate) !== start || opening.has(id)) continue;
      for (const { account, debit, credit } of lines) if (isResult(account)) net[account] = add(net[account] ?? ZERO, subtract(debit, credit));
    }
    return { start, net };
  });
}

export interface AccountSpending {
  readonly account: AccountCode;
  readonly amount: Cents;
}

/** Where the money went, by expense account. */
export const spendingBy = ({ net }: MonthActivity): readonly AccountSpending[] =>
  (Object.entries(net) as [AccountCode, Cents][]).filter(([code]) => accountOf(code).category === "Expense").map(([account, amount]) => ({ account, amount }));

export const spendingOf = (month: MonthActivity): Cents => sumBy(spendingBy(month), ({ amount }) => amount);

/** Sales less returns. */
export const revenueOf = ({ net }: MonthActivity): Cents =>
  subtract(ZERO, sumBy((Object.entries(net) as [AccountCode, Cents][]).filter(([code]) => accountOf(code).category === "Revenue"), ([, amount]) => amount));

/**
 * What is left of the revenue. Below zero, more was spent than earned. It is no profit: what stock cost is not in it,
 * because these books keep stock as an asset and never post its use.
 */
export const resultOf = (month: MonthActivity): Cents => subtract(revenueOf(month), spendingOf(month));
