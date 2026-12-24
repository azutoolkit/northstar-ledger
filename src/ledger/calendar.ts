export type IsoDate = `${number}-${number}-${number}`;

const ISO_DATE = /^\d{4}-\d{2}-\d{2}$/;
const DAY_MS = 86_400_000;

const toTime = (date: IsoDate): number => Date.parse(`${date}T00:00:00Z`);

export function isIsoDate(text: string): text is IsoDate {
  if (!ISO_DATE.test(text)) return false;
  const time = Date.parse(`${text}T00:00:00Z`);
  return !Number.isNaN(time) && new Date(time).toISOString().startsWith(text);
}

export function dateOf(instant: string | number): IsoDate {
  const text = new Date(instant).toISOString().slice(0, 10);
  if (!isIsoDate(text)) throw new RangeError(`Not a date: ${instant}`);
  return text;
}

export const addDays = (date: IsoDate, days: number): IsoDate => dateOf(toTime(date) + days * DAY_MS);

export const daysBetween = (from: IsoDate, to: IsoDate): number => Math.round((toTime(to) - toTime(from)) / DAY_MS);

const MONTH = new Intl.DateTimeFormat("en-US", { month: "long", year: "numeric", timeZone: "UTC" });

/** "December 2026" */
export const monthName = (date: IsoDate): string => MONTH.format(toTime(date));

/** The first day of the month `back` months before the one `date` is in. */
export function monthStart(date: IsoDate, back = 0): IsoDate {
  const month = Number(date.slice(0, 4)) * 12 + Number(date.slice(5, 7)) - 1 - back;
  return dateOf(Date.UTC(Math.floor(month / 12), month % 12));
}

export interface Period {
  readonly start: IsoDate;
  readonly end: IsoDate;
  readonly status: "OPEN" | "LOCKED";
}

export const isPeriodOpen = (periods: readonly Period[], date: IsoDate): boolean =>
  periods.some((period) => period.status === "OPEN" && period.start <= date && date <= period.end);
