import { now, today } from "@/data/clock";
import { type IsoDate, dateOf, daysBetween } from "@/ledger/calendar";
import type { Cents } from "@/ledger/money";

const format = (options: Intl.DateTimeFormatOptions) => {
  const formatter = new Intl.DateTimeFormat("en-US", { timeZone: "UTC", ...options });
  return (date: string) => formatter.format(new Date(date));
};

export const shortDate = format({ month: "short", day: "numeric" });
export const mediumDate = format({ month: "short", day: "numeric", year: "numeric" });
export const longDate = format({ month: "long", day: "numeric", year: "numeric" });
export const shortMonth = format({ month: "short" });
export const fullMonth = format({ month: "long" });
export const dateTime = format({ month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });

export function age(instant: string): string {
  const minutes = Math.max(0, Math.round((Date.parse(now()) - Date.parse(instant)) / 60_000));
  if (minutes < 60) return `${minutes}m`;
  const hours = Math.round(minutes / 60);
  return hours < 24 ? `${hours}h` : `${Math.round(hours / 24)}d`;
}

export function dayLabel(date: IsoDate): string {
  const days = daysBetween(date, today());
  if (days === 0) return "Today";
  if (days === 1) return "Yesterday";
  return shortDate(date);
}

export function dueLabel(date: IsoDate): string {
  const days = daysBetween(today(), date);
  if (days === 0) return "Due today";
  if (days < 0) return `${-days} ${days === -1 ? "day" : "days"} late`;
  return `Due ${shortDate(date)}`;
}

export const partlyPaidLabel = (dueDate: IsoDate): string => `Partly paid, ${dueLabel(dueDate).replace(/^Due/, "due")}`;

export const isToday = (instant: string): boolean => dateOf(instant) === today();

/** Shows only the end of an account number, the way banks do. */
export const maskedAccount = (last4: string): string => `••${last4}`;

export const plural = (count: number, one: string, many: string): string => `${count} ${count === 1 ? one : many}`;

const COMPACT = new Intl.NumberFormat("en-US", { notation: "compact", maximumFractionDigits: 1 });

/** "12.4K", where there is no room for more. The exact amount is always somewhere near. */
export const compactMoney = (amount: Cents): string => COMPACT.format(amount / 100);
