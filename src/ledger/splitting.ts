import { type AccountCode, type Chart, billableAccounts, findAccount, whyNot } from "./accounts";
import { type JournalLine, credit, debit } from "./journal";
import { type Cents, ZERO, add, sumBy } from "./money";
import { type Result, fail, ok } from "./result";

/** What one account takes of a bill. */
export interface Part {
  readonly account: AccountCode;
  readonly amount: Cents;
}

/** What a bill is for. `split` is only there for more than one account, and `account` is then the first of them. */
export interface Charge {
  readonly amount: Cents;
  readonly account: AccountCode;
  readonly split?: readonly Part[];
}

export const MOST_PARTS = 20;

export const partsOf = ({ account, amount, split }: Charge): readonly Part[] => (split?.length ? split : [{ account, amount }]);

/** One part for each account, in the order they were first named. */
export function merged(parts: readonly Part[]): readonly Part[] {
  const totals = new Map<AccountCode, Cents>();
  for (const { account, amount } of parts) totals.set(account, add(totals.get(account) ?? ZERO, amount));
  return [...totals].map(([account, amount]) => ({ account, amount }));
}

/** The same charge over these parts: a single one is no split. */
export function chargeOver(amount: Cents, parts: readonly [Part, ...Part[]]): Charge {
  const settled = merged(parts);
  const { account } = parts[0];
  return settled.length > 1 ? { amount, account, split: settled } : { amount, account };
}

/** The charge in its one proper form, or what is wrong with it. */
export function settledCharge(accounts: Chart, { amount, account, split }: Charge, what: "bill" | "credit" = "bill"): Result<Charge> {
  const [first, ...rest] = partsOf({ amount, account, ...(split ? { split } : {}) });
  if (!first) return fail("invalid_input", "Choose an account.");
  const parts = [first, ...rest] as const;
  if (parts.length > MOST_PARTS) return fail("invalid_input", `A ${what} can be split over at most ${MOST_PARTS} accounts.`);
  if (parts.some((part) => part.amount <= 0)) return fail("invalid_input", "Each part must be above zero.");
  if (parts.some((part) => part.amount > amount) || sumBy(parts, (part) => part.amount) !== amount) return fail("invalid_input", `The parts must come to the amount of the ${what}.`);
  const allowed = billableAccounts(accounts);
  const wrong = parts.find((part) => !findAccount(allowed, part.account));
  if (wrong) return fail("invalid_input", whyNot(accounts, wrong.account, (name) => `A ${what} cannot be charged to ${name}.`));
  return ok(chargeOver(amount, [first, ...rest]));
}

export const sameCharge = (one: Charge, other: Charge): boolean => {
  const [mine, theirs] = [partsOf(one), partsOf(other)];
  return one.amount === other.amount && mine.length === theirs.length && mine.every(({ account, amount }, index) => theirs[index]?.account === account && theirs[index].amount === amount);
};

/** The entry approving these terms would post. The preview and the posting both use this. */
export const billLines = (charge: Charge): readonly JournalLine[] => [...partsOf(charge).map(({ account, amount }) => debit(account, amount)), credit("2010", charge.amount)];

/** A credit from the vendor is the same bill turned round. */
export const creditLines = (charge: Charge): readonly JournalLine[] => [debit("2010", charge.amount), ...partsOf(charge).map(({ account, amount }) => credit(account, amount))];
