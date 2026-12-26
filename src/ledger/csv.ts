import type { Cents } from "./money";

export const amountText = (amount: Cents): string => (amount / 100).toFixed(2);

/** A spreadsheet runs what starts like this as a formula. */
const FORMULA = /^[=+\-@\t\r]/;
export const quoted = (cell: string): string => `"${(FORMULA.test(cell) ? `'${cell}` : cell).replaceAll('"', '""')}"`;
