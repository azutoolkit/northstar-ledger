import { type Account, type AccountCode, type AccountPurpose, categoryOf, findAccount, isAccountCode, isNeeded, isOwnAccount } from "./accounts";
import { type Books, findById } from "./books";
import { cleanName } from "./names";
import { type Result, fail, ok } from "./result";
import { type Charge, partsOf } from "./splitting";

/** Changes to the company's list of accounts. The number, and with it the kind of account, never changes. What is left out stays. */
export type AccountCommand =
  | { readonly type: "add_account"; readonly code: string; readonly name: string; readonly purpose?: AccountPurpose }
  | { readonly type: "change_account"; readonly code: AccountCode; readonly name?: string; readonly retired?: boolean }
  | { readonly type: "remove_account"; readonly code: AccountCode };

export interface AccountOutcome {
  readonly kind: "account_added" | "account_changed" | "account_removed";
  readonly account: Account;
}

export const LONGEST_ACCOUNT_NAME = 60;
/** Northstar will need these itself. */
const KEPT_FREE: readonly string[] = ["2300"];

type Applied = Result<{ books: Books; outcome: AccountOutcome }>;

const byCode = (one: Account, other: Account): number => (one.code < other.code ? -1 : 1);

export function applyAccountCommand(books: Books, command: AccountCommand, { actorId }: { readonly actorId: string }): Applied {
  if (findById(books.people, actorId)?.access !== "OWNER") return fail("not_allowed", "Only an owner can change the accounts.");
  switch (command.type) {
    case "add_account":
      return add(books, command);
    case "change_account":
      return change(books, command);
    case "remove_account":
      return remove(books, command.code);
  }
}

function add(books: Books, { code, name: typed, purpose }: Extract<AccountCommand, { type: "add_account" }>): Applied {
  if (!isAccountCode(code)) return fail("invalid_input", "An account number has 4 to 6 digits and does not start with 0.");
  if (KEPT_FREE.includes(code)) return fail("invalid_input", `${code} is kept free for an account Northstar will need. Choose another number.`);
  const taken = findAccount(books.accounts, code);
  if (taken) return fail("invalid_input", `${code} is ${taken.name} already.`);
  if ((purpose === "LASTING" && categoryOf(code) !== "Asset") || (purpose === "LOAN" && categoryOf(code) !== "Liability")) {
    return fail("invalid_input", "Only an asset can be kept for years, and only a liability can be a loan.");
  }
  const name = readName(books, code, typed);
  if (!name.ok) return name;
  const account: Account = { code, name: name.value, ...(purpose ? { purpose } : {}) };
  return ok({ books: { ...books, accounts: [...books.accounts, account].sort(byCode) }, outcome: { kind: "account_added", account } });
}

function change(books: Books, command: Extract<AccountCommand, { type: "change_account" }>): Applied {
  const { code } = command;
  const known = findAccount(books.accounts, code);
  if (!known) return missing(code);
  const name = command.name === undefined ? ok(known.name) : readName(books, code, command.name);
  if (!name.ok) return name;
  const retired = command.retired ?? Boolean(known.retired);
  if (retired && !known.retired) {
    if (isNeeded(code)) return fail("wrong_state", `Northstar posts to ${known.name} by itself, so it cannot be retired.`);
    const waiting = whatWaits(books, code);
    if (waiting) return fail("wrong_state", `${waiting} uses ${known.name}. Change it there first.`);
  }
  const account: Account = { code, name: name.value, ...(known.purpose ? { purpose: known.purpose } : {}), ...(retired ? { retired } : {}) };
  const accounts = books.accounts.map((other) => (other.code === code ? account : other));
  return ok({ books: { ...books, accounts }, outcome: { kind: "account_changed", account } });
}

function remove(books: Books, code: AccountCode): Applied {
  const account = findAccount(books.accounts, code);
  if (!account) return missing(code);
  if (!isOwnAccount(code)) return fail("wrong_state", "Accounts that came with Northstar can be retired, but not removed.");
  const waiting = whatWaits(books, code);
  if (waiting) return fail("wrong_state", `${waiting} uses ${account.name}. Change it there first.`);
  if (isNamed(books, code)) return fail("wrong_state", `These books name ${account.name} already, so it can only be retired.`);
  return ok({ books: { ...books, accounts: books.accounts.filter((other) => other.code !== code) }, outcome: { kind: "account_removed", account } });
}

const missing = (code: string): Result<never> => fail("not_found", `There is no account ${code}.`);

/** An account has a balance from its first entry on, also when that is zero again. A bill that was refused names one too. */
const isNamed = ({ balances, proposals, invoices }: Books, code: AccountCode): boolean =>
  balances[code] !== undefined || proposals.some((proposal) => names(proposal, code)) || invoices.some(({ items }) => items.some(({ account }) => account === code));

const names = (charge: Charge, code: AccountCode): boolean => charge.account === code || partsOf(charge).some(({ account }) => account === code);

function readName(books: Books, code: AccountCode, typed: string): Result<string> {
  const name = cleanName(typed, LONGEST_ACCOUNT_NAME);
  if (name === null) return fail("invalid_input", `Give the account a name of up to ${LONGEST_ACCOUNT_NAME} characters, without a link.`);
  const same = books.accounts.find((other) => other.code !== code && other.name.toLowerCase() === name.toLowerCase());
  return same ? fail("invalid_input", `${same.code} is called ${same.name} already.`) : ok(name);
}

/** Whatever is still to be posted would fail with an account nobody can use. */
function whatWaits({ proposals, invoices }: Books, code: AccountCode): string | undefined {
  if (proposals.some((proposal) => proposal.status === "PENDING" && names(proposal, code))) return "A bill that waits in the queue";
  return invoices.some(({ state, items }) => state === "DRAFT" && items.some(({ account }) => account === code)) ? "A draft invoice" : undefined;
}
