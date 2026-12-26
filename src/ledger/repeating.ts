import { type Books, findById } from "./books";
import { type IsoDate, addDays, dateOf, daysBetween, monthStart } from "./calendar";
import type { Applied, Context } from "./commands";
import { type InvoiceItem, invoiceTotal } from "./invoices";
import { checkTerms, tidyItems } from "./invoicing";
import { checkOwnersLimit } from "./limits";
import { type Result, fail, ok } from "./result";

export const RHYTHMS = ["WEEK", "MONTH", "QUARTER", "YEAR"] as const;
export type Rhythm = (typeof RHYTHMS)[number];

export interface RepeatingTerms {
  readonly customerId: string;
  readonly items: readonly InvoiceItem[];
  readonly taxBps: number;
  readonly every: Rhythm;
  /** All the others are counted from it. */
  readonly firstDay: IsoDate;
  readonly lastDay?: IsoDate;
  /** Whether each invoice is finalized and mailed without a person. Otherwise it waits as a draft. */
  readonly sends: boolean;
}

/** An invoice that comes back. The server writes one on each of its days (`server/src/jobs/repeating.cr`). */
export interface RepeatingInvoice extends RepeatingTerms {
  readonly id: string;
  /** The address its customer had when sending was allowed. Mail goes nowhere else without a person. */
  readonly sendsTo?: string;
  /** The next day to bill. Missing while it is paused, and once there is none left. */
  readonly nextOn?: IsoDate;
  /** The last day that was billed. */
  readonly billedOn?: IsoDate;
  readonly paused: boolean;
  readonly stopped: boolean;
  /** Who set it up as it is now. What is sent by itself is sent because they allowed it. */
  readonly preparedBy: string;
  readonly revision: number;
}

interface OnRepeating {
  readonly repeatingId: string;
  readonly revision: number;
}

export type RepeatingCommand =
  /** Whoever makes one chooses its id. Its revision is zero before there is one. */
  | (OnRepeating & { readonly type: "save_repeating"; readonly terms: RepeatingTerms })
  | (OnRepeating & { readonly type: "pause_repeating" })
  | (OnRepeating & { readonly type: "resume_repeating" })
  | (OnRepeating & { readonly type: "stop_repeating" });

export interface RepeatingOutcome {
  readonly kind: "repeating_invoice";
  readonly did: RepeatingCommand["type"];
  readonly repeating: RepeatingInvoice;
}

/** How far ahead the first day may be. */
export const DAYS_AHEAD = 1_830;

const MONTHS = { MONTH: 1, QUARTER: 3, YEAR: 12 } as const;

type Dated = Pick<RepeatingTerms, "every" | "firstDay" | "lastDay">;

/** Counted from the first day each time, so the 31st is the 31st again after a shorter month. */
function dayAfter({ every, firstDay }: Dated, count: number): IsoDate {
  if (every === "WEEK") return addDays(firstDay, 7 * count);
  const start = monthStart(firstDay, -MONTHS[every] * count);
  const last = addDays(monthStart(start, -1), -1);
  const same = addDays(start, daysBetween(monthStart(firstDay), firstDay));
  return same < last ? same : last;
}

/** The first of its days on or after `from`, or nothing when that is past the last one. */
export function nextDay(dated: Dated, from: IsoDate): IsoDate | undefined {
  const { every, firstDay, lastDay } = dated;
  // Never more of them than have passed: a week has 7 days, and a month at most 31.
  let count = Math.max(0, Math.floor(daysBetween(firstDay, from) / (every === "WEEK" ? 7 : 31 * MONTHS[every])));
  while (dayAfter(dated, count) < from) count += 1;
  const day = dayAfter(dated, count);
  return lastDay !== undefined && day > lastDay ? undefined : day;
}

/** The next few, for somebody who chooses. */
export function daysAhead(dated: Dated, from: IsoDate, most: number): readonly IsoDate[] {
  const days: IsoDate[] = [];
  let day = nextDay(dated, from);
  while (day && days.length < most) {
    days.push(day);
    day = nextDay(dated, addDays(day, 1));
  }
  return days;
}

export type RepeatingStatus = "Active" | "Paused" | "Ended" | "Stopped";

export function repeatingStatus({ stopped, paused, nextOn }: RepeatingInvoice): RepeatingStatus {
  if (stopped) return "Stopped";
  if (paused) return "Paused";
  return nextOn ? "Active" : "Ended";
}

/** Those that still bill, the next one first, then the paused ones. */
export const standing = (repeating: readonly RepeatingInvoice[]): readonly RepeatingInvoice[] =>
  repeating.filter(({ stopped }) => !stopped).toSorted((one, other) => (one.nextOn ?? "9999").localeCompare(other.nextOn ?? "9999"));

/** From the first day that is neither past nor billed. */
const openFrom = (today: IsoDate, billedOn: IsoDate | undefined): IsoDate => (billedOn !== undefined && billedOn >= today ? addDays(billedOn, 1) : today);

function current(books: Books, { repeatingId, revision }: OnRepeating): Result<RepeatingInvoice> {
  const repeating = findById(books.repeating, repeatingId);
  if (!repeating) return fail("not_found", "This repeating invoice does not exist.");
  if (repeating.revision !== revision) return fail("stale", "This repeating invoice changed while you were looking. Review it again.");
  if (repeating.stopped) return fail("wrong_state", "This repeating invoice was stopped.");
  return ok(repeating);
}

/** Whether this person may let it go out without anybody looking. */
function checkSending(books: Books, terms: RepeatingTerms, actorId: string): Result<Pick<RepeatingInvoice, "sendsTo">> {
  if (!terms.sends) return ok({});
  const sendsTo = findById(books.customers, terms.customerId)?.email;
  if (!sendsTo) return fail("invalid_input", "This customer has no email address, so nothing can be sent.");
  const allowed = checkOwnersLimit(books, actorId, invoiceTotal(terms));
  return allowed.ok ? ok({ sendsTo }) : allowed;
}

function check(books: Books, terms: RepeatingTerms, before: RepeatingInvoice | undefined, { actorId, now }: Context): Result<RepeatingTerms & Pick<RepeatingInvoice, "sendsTo">> {
  const { customerId, items, taxBps, every, firstDay, lastDay, sends } = terms;
  const checked = checkTerms(books, { customerId, items, taxBps, issueDate: firstDay, dueDate: firstDay });
  if (!checked.ok) return checked;
  const today = dateOf(now);
  if (firstDay !== before?.firstDay) {
    if (firstDay < today) return fail("invalid_input", "The first day has passed.");
    if (firstDay > addDays(today, DAYS_AHEAD)) return fail("invalid_input", "The first day is too far ahead.");
  }
  if (lastDay !== undefined && lastDay < firstDay) return fail("invalid_input", "The last day is before the first.");
  const sending = checkSending(books, terms, actorId);
  if (!sending.ok) return sending;
  return ok({ customerId, items: tidyItems(items), taxBps, every, firstDay, ...(lastDay === undefined ? {} : { lastDay }), sends, ...sending.value });
}

const store = (books: Books, repeating: RepeatingInvoice): Books => ({
  ...books,
  repeating: findById(books.repeating, repeating.id) ? books.repeating.map((each) => (each.id === repeating.id ? repeating : each)) : [...books.repeating, repeating],
});

const finish = (books: Books, did: RepeatingCommand["type"], repeating: RepeatingInvoice): Result<Applied> =>
  ok({ books: store(books, repeating), outcome: { kind: "repeating_invoice", did, repeating } });

const sameDays = (one: Dated, other: Dated): boolean => one.every === other.every && one.firstDay === other.firstDay;

function save(books: Books, command: Extract<RepeatingCommand, { type: "save_repeating" }>, context: Context): Result<Applied> {
  const isNew = command.revision === 0 && !findById(books.repeating, command.repeatingId);
  const found = isNew ? ok(undefined) : current(books, command);
  if (!found.ok) return found;
  const before = found.value;
  const terms = check(books, command.terms, before, context);
  if (!terms.ok) return terms;
  // A day that is due already stays due, unless the days themselves changed.
  const from = before?.nextOn && sameDays(before, terms.value) ? before.nextOn : openFrom(dateOf(context.now), before?.billedOn);
  const nextOn = nextDay(terms.value, from);
  if (!nextOn) return fail("invalid_input", "No day is left before the last one.");
  const paused = before?.paused ?? false;
  return finish(books, command.type, {
    ...terms.value, id: command.repeatingId, ...(paused ? {} : { nextOn }), ...(before?.billedOn ? { billedOn: before.billedOn } : {}),
    paused, stopped: false, preparedBy: context.actorId, revision: command.revision + 1,
  });
}

export function applyRepeatingCommand(books: Books, command: RepeatingCommand, context: Context): Result<Applied> {
  if (command.type === "save_repeating") return save(books, command, context);
  const found = current(books, command);
  if (!found.ok) return found;
  const { nextOn, ...rest } = found.value;
  const repeating: RepeatingInvoice = { ...rest, revision: command.revision + 1 };
  switch (command.type) {
    case "pause_repeating":
      if (!nextOn) return fail("wrong_state", "This repeating invoice is not active.");
      return finish(books, command.type, { ...repeating, paused: true });
    case "resume_repeating": {
      if (!repeating.paused) return fail("wrong_state", "This repeating invoice is not paused.");
      const sending = checkSending(books, repeating, context.actorId);
      if (!sending.ok) return sending;
      // What passed meanwhile is not billed any more.
      const next = nextDay(repeating, openFrom(dateOf(context.now), repeating.billedOn));
      return finish(books, command.type, { ...repeating, ...sending.value, ...(next ? { nextOn: next } : {}), paused: false });
    }
    case "stop_repeating":
      return finish(books, command.type, { ...repeating, paused: false, stopped: true });
  }
}
