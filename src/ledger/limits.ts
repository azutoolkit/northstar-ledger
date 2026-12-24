import { type Books, findById } from "./books";
import { type Cents, formatMoney } from "./money";
import { type Result, fail, ok } from "./result";

/** Money that leaves the books with no bill and no second person behind it is for an owner, once it passes the two-person limit. */
export function checkOwnersLimit(books: Pick<Books, "people" | "policy">, actorId: string, amount: Cents): Result<Cents> {
  const { dualApprovalAbove } = books.policy;
  if (amount <= dualApprovalAbove || findById(books.people, actorId)?.access === "OWNER") return ok(amount);
  return fail("not_allowed", `Above ${formatMoney(dualApprovalAbove)}, only an owner may do this.`);
}
