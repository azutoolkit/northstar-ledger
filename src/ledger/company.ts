import { type Books, type PolicySettings, findById } from "./books";
import type { Customer } from "./invoices";
import { MOST } from "./money";
import { cleanName } from "./names";
import { type Result, fail, ok } from "./result";

/** Changes to the company itself. None of them posts anything. */
export type CompanyCommand =
  /** Only what changes is named, so two owners who change different things do not undo each other. */
  | { readonly type: "change_policy"; readonly changes: Partial<PolicySettings> }
  | { readonly type: "add_customer"; readonly customer: Customer };

export type CompanyOutcome =
  | { readonly kind: "policy_changed"; readonly policy: PolicySettings }
  | { readonly kind: "customer_added"; readonly customer: Customer };

const LONGEST_NAME = 200;
const ID = /^[A-Za-z0-9-]{1,64}$/;
const EMAIL = /^[^\s@<>"',;]+@[^\s@<>"',;]+\.[^\s@<>"',;]+$/;

export const isEmail = (text: string): boolean => text.length <= 254 && EMAIL.test(text);

const between = (value: number | undefined, least: number, most: number): boolean =>
  value === undefined || (Number.isInteger(value) && value >= least && value <= most);

type Applied = Result<{ books: Books; outcome: CompanyOutcome }>;

export function applyCompanyCommand(books: Books, command: CompanyCommand, { actorId }: { readonly actorId: string }): Applied {
  return command.type === "change_policy" ? changePolicy(books, command.changes, actorId) : addCustomer(books, command.customer);
}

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

function addCustomer(books: Books, { id, name: typed, termsDays, email: address }: Customer): Applied {
  const name = cleanName(typed, LONGEST_NAME);
  const email = address?.trim().toLowerCase();
  if (!ID.test(id) || findById(books.customers, id)) return fail("invalid_input", "This customer cannot be added again.");
  if (name === null) return fail("invalid_input", "Give the customer a name, without a link.");
  if (books.customers.some((customer) => customer.name.toLowerCase() === name.toLowerCase())) return fail("invalid_input", `${name} is a customer already.`);
  if (email && !isEmail(email)) return fail("invalid_input", "This is not an email address.");
  if (!between(termsDays, 0, 365)) return fail("invalid_input", "Give them between 0 and 365 days to pay.");
  const customer: Customer = { id, name, termsDays, ...(email ? { email } : {}) };
  return ok({ books: { ...books, customers: [...books.customers, customer] }, outcome: { kind: "customer_added", customer } });
}
