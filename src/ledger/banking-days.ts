import { type IsoDate, addDays, dateOf } from "./calendar";

const SUNDAY = 0;
const MONDAY = 1;
const THURSDAY = 4;
const SATURDAY = 6;

const weekday = (date: IsoDate): number => new Date(`${date}T00:00:00Z`).getUTCDay();

const day = (year: number, month: number, date: number): IsoDate => dateOf(Date.UTC(year, month - 1, date));

/** The `nth` such weekday of a month, counted from 1. */
function nth(year: number, month: number, wanted: number, count: number): IsoDate {
  const first = day(year, month, 1);
  return addDays(first, ((wanted - weekday(first) + 7) % 7) + (count - 1) * 7);
}

/** The Federal Reserve moves a holiday on a Sunday to Monday. One on a Saturday is not made up for. */
const observed = (date: IsoDate): IsoDate => (weekday(date) === SUNDAY ? addDays(date, 1) : date);

const holidays = (year: number): readonly IsoDate[] => [
  observed(day(year, 1, 1)),
  nth(year, 1, MONDAY, 3),
  nth(year, 2, MONDAY, 3),
  addDays(nth(year, 6, MONDAY, 1), -7),
  observed(day(year, 6, 19)),
  observed(day(year, 7, 4)),
  nth(year, 9, MONDAY, 1),
  nth(year, 10, MONDAY, 2),
  observed(day(year, 11, 11)),
  nth(year, 11, THURSDAY, 4),
  observed(day(year, 12, 25)),
];

/** Whether American banks settle payments that day. */
export function isBankingDay(date: IsoDate): boolean {
  const onDay = weekday(date);
  return onDay !== SUNDAY && onDay !== SATURDAY && !holidays(Number(date.slice(0, 4))).includes(date);
}

/** The first banking day after `date`. */
export function nextBankingDay(date: IsoDate): IsoDate {
  const next = addDays(date, 1);
  return isBankingDay(next) ? next : nextBankingDay(next);
}
