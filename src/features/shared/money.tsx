import { type Cents, formatMoney } from "@/ledger/money";
import { cx } from "@/ui/cx";

/** Every amount in the product. Fixed-width figures, so a column of them lines up on the decimal point. */
export function Money({ amount, className }: { readonly amount: Cents; readonly className?: string }) {
  return <span className={cx("figures", className)}>{formatMoney(amount)}</span>;
}
