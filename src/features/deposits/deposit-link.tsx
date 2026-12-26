import Link from "next/link";
import type { ReactNode } from "react";
import type { Deposit } from "@/ledger/deposits";
import { linkStyle } from "@/features/shared/link-style";

/** A deposit has no number, so it is named by its customer or its day, and found on the customer's page. */
export function DepositLink({ deposit, children }: { readonly deposit: Deposit; readonly children: ReactNode }) {
  return <Link href={`/customers/${encodeURIComponent(deposit.customerId)}?deposit=${encodeURIComponent(deposit.id)}`} className={linkStyle}>{children}</Link>;
}
