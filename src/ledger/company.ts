import { type Books, type PolicySettings, findById } from "./books";
import type { Customer } from "./invoices";
import { type Letterhead, type LetterheadChanges, changeLetterhead, changeLogo, readAddress } from "./letterhead";
import { MOST } from "./money";
import { cleanName } from "./names";
import { type Result, fail, ok } from "./result";

/** Changes to the company itself. None of them posts anything. */
export type CompanyCommand =
  /** Only what changes is named, so two owners who change different things do not undo each other. */
  | { readonly type: "change_policy"; readonly changes: Partial<PolicySettings> }
  | { readonly type: "add_customer"; readonly customer: Customer }
  /** The name stays: invoices went out under it. Without an email there are no reminders. */
  | { readonly type: "change_customer"; readonly customerId: string; readonly termsDays: number; readonly email?: string; readonly address?: string }
  | { readonly type: "change_letterhead"; readonly changes: LetterheadChanges }
  | { readonly type: "change_logo"; readonly logo: string };

export type CompanyOutcome =
  | { readonly kind: "policy_changed"; readonly policy: PolicySettings }
  | { readonly kind: "letterhead_changed"; readonly letterhead: Letterhead }
  | { readonly kind: "customer_added" | "customer_changed"; readonly customer: Customer };

const LONGEST_NAME = 200;
const ID = /^[A-Za-z0-9-]{1,64}$/;
const EMAIL = /^[^\s@<>"',;]+@[^\s@<>"',;]+\.[^\s@<>"',;]+$/;

export const isEmail = (text: string): boolean => text.length <= 254 && EMAIL.test(text);

const between = (value: number | undefined, least: number, most: number): boolean =>
  value === undefined || (Number.isInteger(value) && value >= least && value <= most);

type Applied = Result<{ books: Books; outcome: CompanyOutcome }>;

export function applyCompanyCommand(books: Books, command: CompanyCommand, { actorId }: { readonly actorId: string }): Applied {
  switch (command.type) {
    case "change_policy":
      return changePolicy(books, command.changes, actorId);
    case "add_customer":
      return addCustomer(books, command.customer);
    case "change_customer":
      return changeCustomer(books, command);
    case "change_letterhead":
      return withLetterhead(books, changeLetterhead(books, command.changes, actorId));
    case "change_logo":
      return withLetterhead(books, changeLogo(books, command.logo, actorId));
  }
}

const withLetterhead = (books: Books, letterhead: Result<Letterhead>): Applied =>
  letterhead.ok ? ok({ books: { ...books, letterhead: letterhead.value }, outcome: { kind: "letterhead_changed", letterhead: letterhead.value } }) : letterhead;

function changePolicy(books: Books, changes: Partial<PolicySettings>, actorId: string): Applied {
  if (findById(books.people, actorId)?.access !== "OWNER") return fail("not_allowed", "Only an owner can change this.");
  const isPossible =
    between(changes.autoLimit, 0, MOST) &&
    between(changes.dualApprovalAbove, 0, MOST) &&
    between(changes.minConfidence, 50, 100) &&
    between(changes.salesTaxBps, 0, 10_000);
  if (!isPossible) return fail("invalid_input", "This is more or less than it can be.");
  const policy = { ...books.policy, ...changes };
  return ok({ books: { ...books, policy }, outcome: { kind: "policy_changed", policy } });
}

function readTerms({ termsDays, email: typed, address }: Pick<Customer, "termsDays" | "email" | "address">): Result<Pick<Customer, "termsDays" | "email" | "address">> {
  const email = typed?.trim().toLowerCase();
  if (!between(termsDays, 0, 365)) return fail("invalid_input", "Give them between 0 and 365 days to pay.");
  if (email && !isEmail(email)) return fail("invalid_input", "This is not an email address.");
  const lines = readAddress(address);
  return lines.ok ? ok({ termsDays, ...(email ? { email } : {}), ...lines.value }) : lines;
}

function changeCustomer(books: Books, command: Extract<CompanyCommand, { type: "change_customer" }>): Applied {
  const known = findById(books.customers, command.customerId);
  if (!known) return fail("not_found", "This customer is not in these books.");
  const terms = readTerms(command);
  if (!terms.ok) return terms;
  const customer: Customer = { id: known.id, name: known.name, ...terms.value };
  const customers = books.customers.map((other) => (other.id === customer.id ? customer : other));
  return ok({ books: { ...books, customers }, outcome: { kind: "customer_changed", customer } });
}

function addCustomer(books: Books, { id, name: typed, ...given }: Customer): Applied {
  const name = cleanName(typed, LONGEST_NAME);
  if (!ID.test(id) || findById(books.customers, id)) return fail("invalid_input", "This customer cannot be added again.");
  if (name === null) return fail("invalid_input", "Give the customer a name, without a link.");
  if (books.customers.some((customer) => customer.name.toLowerCase() === name.toLowerCase())) return fail("invalid_input", `${name} is a customer already.`);
  const terms = readTerms(given);
  if (!terms.ok) return terms;
  const customer: Customer = { id, name, ...terms.value };
  return ok({ books: { ...books, customers: [...books.customers, customer] }, outcome: { kind: "customer_added", customer } });
}
