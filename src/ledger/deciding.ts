import { type AccountCode, directAccounts, findAccount, whyNot } from "./accounts";
import { type Books, findById } from "./books";
import { dateOf, isPeriodOpen } from "./calendar";
import type { Applied, Context } from "./commands";
import { amountCredited, invoiceTotal, returnLines } from "./invoices";
import { type JournalEntry, type JournalLine, credit, debit, post, reversedLines } from "./journal";
import { checkOwnersLimit } from "./limits";
import { type Cents, add, cents, sumBy } from "./money";
import { type Movement, isUndecided, movementLabel } from "./payouts";
import { type Result, fail, ok } from "./result";

/** Money given back to a customer, or anything else that has an account of its own. */
export type MovementReason = { readonly kind: "return" } | { readonly kind: "account"; readonly account: AccountCode };

interface OnMovement {
  readonly movementId: string;
  readonly revision: number;
}

export type MovementCommand =
  | (OnMovement & { readonly type: "post_movement"; readonly how: MovementReason })
  | (OnMovement & { readonly type: "reopen_movement" });

export interface MovementOutcome {
  readonly kind: "movement";
  readonly did: MovementCommand["type"];
  readonly movement: Movement;
  readonly entry: JournalEntry;
}

function findMovement(books: Books, { movementId, revision }: OnMovement): Result<Movement> {
  const movement = findById(books.movements, movementId);
  if (!movement) return fail("not_found", "This is not in the books.");
  if (movement.revision !== revision) return fail("stale", "This changed while you were looking. Review it again.");
  return ok(movement);
}

const finish = (books: Books, did: MovementCommand["type"], movement: Movement, entry: JournalEntry): Result<Applied> =>
  ok({
    books: { ...books, movements: books.movements.map((candidate) => (candidate.id === movement.id ? movement : candidate)) },
    outcome: { kind: "movement", did, movement, entry },
  });

/** What was given back on an invoice before, through a service. */
export const returnedOn = ({ movements }: Pick<Books, "movements">, invoiceId: string): Cents =>
  cents(-sumBy(movements.filter((movement) => movement.invoiceId === invoiceId && movement.posted?.to === "return"), ({ amount }) => amount));

/** Several small ones count as the one they add up to, as credit notes do. */
function asReturn(books: Books, movement: Movement, context: Context): Result<readonly JournalLine[]> {
  const invoice = movement.invoiceId === undefined ? undefined : findById(books.invoices, movement.invoiceId);
  if (movement.amount > 0 || !invoice) return fail("invalid_input", "Only money given back on an invoice is a return. Choose an account.");
  const amount = cents(-movement.amount);
  const before = add(amountCredited(invoice), returnedOn(books, invoice.id));
  const all = add(before, amount);
  if (all > invoiceTotal(invoice)) return fail("invalid_input", "This is more than the invoice was for. Choose an account.");
  const allowed = checkOwnersLimit(books, context.actorId, all);
  return allowed.ok ? ok(returnLines(invoice, before, amount, "1030")) : allowed;
}

function toAccount(books: Books, { amount }: Movement, account: AccountCode, context: Context): Result<readonly JournalLine[]> {
  if (!findAccount(directAccounts(books.accounts), account)) return fail("invalid_input", whyNot(books.accounts, account, (name) => `${name} only changes through its own documents.`));
  const size = cents(Math.abs(amount));
  const allowed = checkOwnersLimit(books, context.actorId, size);
  if (!allowed.ok) return allowed;
  return ok(amount > 0 ? [debit("1030", size), credit(account, size)] : [debit(account, size), credit("1030", size)]);
}

function postMovement(books: Books, command: Extract<MovementCommand, { type: "post_movement" }>, context: Context): Result<Applied> {
  const found = findMovement(books, command);
  if (!found.ok) return found;
  const movement = found.value;
  if (!isUndecided(movement)) return fail("already_decided", "Nothing is left to say about this.");
  const { how } = command;
  const lines = how.kind === "return" ? asReturn(books, movement, context) : toAccount(books, movement, how.account, context);
  if (!lines.ok) return lines;
  const posted = post(
    books,
    {
      // Its own day, or today when that month is locked, as with a bank line.
      postingDate: isPeriodOpen(books.periods, movement.on) ? movement.on : dateOf(context.now),
      source: { type: "MOVEMENT", id: movement.id }, description: movementLabel(books, movement), lines: lines.value, actorId: context.actorId,
      idempotencyKey: `${movement.id}-r${movement.revision}`,
    },
    context.now,
  );
  if (!posted.ok) return posted;
  const { ledger, entry } = posted.value;
  const to = how.kind === "return" ? "return" : how.account;
  return finish({ ...books, ...ledger }, command.type, { ...movement, posted: { to, entryId: entry.id }, revision: movement.revision + 1 }, entry);
}

/** Takes back what was said, so somebody can say something else. */
function reopenMovement(books: Books, command: Extract<MovementCommand, { type: "reopen_movement" }>, context: Context): Result<Applied> {
  const found = findMovement(books, command);
  if (!found.ok) return found;
  const { posted: made, ...movement } = found.value;
  if (!made) return fail("wrong_state", "Nobody has said what this is.");
  if (movement.bankLineId) return fail("not_reversible", "This is matched to the bank. Undo the match first.");
  const entry = findById(books.journal, made.entryId);
  if (!entry) return fail("not_found", "The entry behind this is missing.");
  const posted = post(
    books,
    {
      postingDate: dateOf(context.now), source: { type: "REVERSAL", id: movement.id }, description: `Reversal of ${entry.description}`,
      lines: reversedLines(entry.lines), actorId: context.actorId, idempotencyKey: `reverse-${entry.id}`, reversesId: entry.id,
    },
    context.now,
  );
  if (!posted.ok) return posted;
  return finish({ ...books, ...posted.value.ledger }, command.type, { ...movement, revision: movement.revision + 1 }, posted.value.entry);
}

export const applyMovementCommand = (books: Books, command: MovementCommand, context: Context): Result<Applied> =>
  command.type === "post_movement" ? postMovement(books, command, context) : reopenMovement(books, command, context);
