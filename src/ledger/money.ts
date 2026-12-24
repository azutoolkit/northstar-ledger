declare const centsBrand: unique symbol;

/** A whole number of cents. The brand keeps plain numbers, which may be fractions, out of the ledger. */
export type Cents = number & { readonly [centsBrand]: true };

export function cents(value: number): Cents {
  if (!Number.isSafeInteger(value)) throw new RangeError(`Money must be a whole number of cents, got ${value}`);
  // Adding zero turns -0 into 0, so a zero balance never prints as "-0.00".
  return (value + 0) as Cents;
}

export const ZERO = cents(0);

/** The most one document may be for: a hundred million, so no sum of them outgrows a whole number. */
export const MOST = cents(9_999_999_999);

export const add = (a: Cents, b: Cents): Cents => cents(a + b);
export const subtract = (a: Cents, b: Cents): Cents => cents(a - b);

export function sumBy<T>(items: readonly T[], amount: (item: T) => Cents): Cents {
  return items.reduce((total, item) => add(total, amount(item)), ZERO);
}

/** `amount × part ÷ whole`, rounded half up. The product is taken in BigInt, where it cannot lose a digit. */
export function share(amount: Cents, part: number, whole: number): Cents {
  if (whole <= 0 || amount < 0 || part < 0) throw new RangeError("A share needs a positive whole");
  return cents(Number((BigInt(amount) * BigInt(part) * 2n + BigInt(whole)) / (BigInt(whole) * 2n)));
}

const TYPED_AMOUNT = /^(\d+|\d{1,3}(?:,\d{3})+)(?:\.(\d{1,2}))?$/;

/** Reads what a person types ("1,250.5") digit by digit, so no fraction is ever rounded. */
export function parseMoney(text: string): Cents | null {
  const match = TYPED_AMOUNT.exec(text.trim().replace(/^\$/, ""));
  if (!match?.[1]) return null;
  const value = Number(match[1].replaceAll(",", "") + (match[2] ?? "").padEnd(2, "0"));
  return Number.isSafeInteger(value) ? cents(value) : null;
}

export function formatMoney(amount: Cents): string {
  const digits = String(Math.abs(amount)).padStart(3, "0");
  const whole = digits.slice(0, -2).replace(/\B(?=(\d{3})+$)/g, ",");
  return `${amount < 0 ? "-" : ""}${whole}.${digits.slice(-2)}`;
}
