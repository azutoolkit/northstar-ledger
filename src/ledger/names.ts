/** Names and numbers as other people write them. The server has the same rules in `server/src/ledger/names.cr`. */

/** What a mail program would turn into a link: "evil.example", and not "J.P. Morgan". */
const LINK = /\/|[^\s.]\.\p{L}{2,}/u;

/** One short line without a link, or null. Names are printed in mails and lists. */
export function cleanName(text: string, longest: number): string | null {
  const name = text.replace(/[\p{C}\p{Z}]+/gu, " ").trim();
  return name === "" || [...name].length > longest || LINK.test(name) ? null : name;
}

/** One line of up to so many characters, or null. */
export function plainLine(text: string, longest: number): string | null {
  const line = text.replace(/[\p{C}\p{Z}]+/gu, " ").trim();
  return line === "" || [...line].length > longest ? null : line;
}

/** A few lines, like an address: each made plain, without empty ones. Null when it is more than there is room for. */
export function cleanLines(text: string, most: number, longest: number): string | null {
  const lines = text.split(/\r\n|\r|\n/).map((line) => line.replace(/[\p{C}\p{Z}]+/gu, " ").trim()).filter(Boolean);
  const clean = lines.join("\n");
  return lines.length > most || [...clean].length > longest ? null : clean;
}

const NOT_IN_A_NUMBER = /[\u0001-\u002f\u003a-\u0040\u005b-\u0060\u007b-\u00bf\u2000-\u206f\u3000]+/g;

/** "INV-2041" and "inv 2041" are one number. */
export const plainNumber = (number: string): string => number.toLowerCase().replace(NOT_IN_A_NUMBER, "");

const FORMS: Readonly<Record<string, string>> = {
  inc: "inc", incorporated: "inc", llc: "llc", llp: "llp", ltd: "ltd", limited: "ltd", corp: "corp", corporation: "corp", co: "co", company: "co",
};

export interface CompanyName {
  readonly base: string;
  /** Inc, LLC and the like, or nothing. */
  readonly form: string;
}

/** "Meridian Supply" and "MERIDIAN SUPPLY, INC." share a base. Letters of every script count. */
export function companyName(name: string): CompanyName {
  const words = name.normalize("NFKC").toLowerCase().split(/[^\p{L}\p{M}\p{N}]+/u).filter(Boolean);
  const base = words.filter((word) => !Object.hasOwn(FORMS, word)).join(" ");
  if (base === "") return { base: words.join(" ") || name.trim(), form: "" };
  return { base, form: words.flatMap((word) => (Object.hasOwn(FORMS, word) ? [FORMS[word]] : [])).join(" ") };
}

/** Two companies whose names differ in nothing but what kind of company they are. */
export function differInForm(one: string, other: string): boolean {
  const [a, b] = [companyName(one), companyName(other)];
  return a.base === b.base && a.form !== b.form;
}
