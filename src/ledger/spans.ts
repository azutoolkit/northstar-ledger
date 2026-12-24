import { type IsoDate, addDays, dateOf, daysBetween, isIsoDate, monthName, monthStart } from "./calendar";

/** The days a statement is about, both ends included. */
export interface Span {
  readonly kind: SpanKind;
  readonly from: IsoDate;
  readonly to: IsoDate;
}

export type SpanKind = "month" | "quarter" | "year" | "days";

const MONTHS = { month: 1, quarter: 3, year: 12 } as const;

function ofMonths(kind: keyof typeof MONTHS, first: IsoDate): Span {
  return { kind, from: first, to: addDays(monthStart(first, -MONTHS[kind]), -1) };
}

/** The month, quarter or year a day is in. */
export function spanAround(kind: keyof typeof MONTHS, day: IsoDate): Span {
  const month = Number(day.slice(5, 7)) - 1;
  return ofMonths(kind, monthStart(day, month % MONTHS[kind]));
}

/** The span before it of the same kind, or after it with -1. */
export function neighbour({ kind, from, to }: Span, back: 1 | -1 = 1): Span {
  if (kind !== "days") return ofMonths(kind, monthStart(from, MONTHS[kind] * back));
  const days = (daysBetween(from, to) + 1) * -back;
  return { kind, from: addDays(from, days), to: addDays(to, days) };
}

const DATE = new Intl.DateTimeFormat("en-US", { month: "long", day: "numeric", year: "numeric", timeZone: "UTC" });
const dayName = (day: IsoDate): string => DATE.format(new Date(day));

/** "December 2026", "October to December 2026", "2026" */
export function spanName({ kind, from, to }: Span): string {
  switch (kind) {
    case "month":
      return monthName(from);
    case "quarter":
      return `${monthName(from).split(" ")[0]} to ${monthName(to)}`;
    case "year":
      return from.slice(0, 4);
    case "days":
      return from === to ? dayName(from) : `${dayName(from)} to ${dayName(to)}`;
  }
}

/** How an address or a file name writes it: `2026-12`, `2026-Q4`, `2026` or `2026-12-03_2026-12-24`. */
export function spanKey({ kind, from, to }: Span): string {
  switch (kind) {
    case "month":
      return from.slice(0, 7);
    case "quarter":
      return `${from.slice(0, 4)}-Q${Math.ceil(Number(from.slice(5, 7)) / 3)}`;
    case "year":
      return from.slice(0, 4);
    case "days":
      return `${from}_${to}`;
  }
}

/** Reads what `spanKey` wrote. Anything else is null. */
export function readSpan(key: string): Span | null {
  const [from, to, ...rest] = key.split("_");
  if (from && to && rest.length === 0) return isIsoDate(from) && isIsoDate(to) && from <= to ? { kind: "days", from, to } : null;
  const [, year, quarter, month] = /^((?:19|20)\d\d)(?:-(?:Q([1-4])|(0[1-9]|1[0-2])))?$/.exec(key) ?? [];
  if (!year) return null;
  const first = dateOf(Date.UTC(Number(year), quarter ? (Number(quarter) - 1) * 3 : month ? Number(month) - 1 : 0));
  return ofMonths(quarter ? "quarter" : month ? "month" : "year", first);
}
