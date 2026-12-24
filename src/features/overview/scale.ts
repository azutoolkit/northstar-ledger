import { type Cents, cents } from "@/ledger/money";

export interface Scale {
  /** Round amounts, the lowest first. Zero is always one of them. */
  readonly ticks: readonly Cents[];
  /** How far up an amount is, from 0 to 100. */
  readonly heightOf: (amount: Cents) => number;
}

/** About this many steps fit without crowding. */
const STEPS = 3;

/** A scale that holds zero and every amount, and begins and ends on a round one. */
export function scaleFor(amounts: readonly Cents[]): Scale {
  const low = Math.min(0, ...amounts);
  const high = Math.max(0, ...amounts);
  const rough = Math.max((high - low) / STEPS, 100);
  const power = 10 ** Math.floor(Math.log10(rough));
  const step = Math.ceil(([1, 2, 2.5, 5, 10].find((size) => size * power >= rough) ?? 10) * power);
  const bottom = Math.floor(low / step);
  const top = Math.max(Math.ceil(high / step), bottom + 1);
  const ticks = Array.from({ length: top - bottom + 1 }, (_, index) => cents((bottom + index) * step));
  return { ticks, heightOf: (amount) => ((amount / step - bottom) / (top - bottom)) * 100 };
}
