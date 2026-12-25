/** A spreadsheet runs what starts like this as a formula. */
const FORMULA = /^[=+\-@\t\r]/;
export const quoted = (cell: string): string => `"${(FORMULA.test(cell) ? `'${cell}` : cell).replaceAll('"', '""')}"`;
