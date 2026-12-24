import type { Metadata } from "next";
import { Suspense } from "react";
import { LedgerScreen } from "@/features/ledger/ledger-screen";

export const metadata: Metadata = { title: "Ledger" };

export default function LedgerPage() {
  return (
    <Suspense>
      <LedgerScreen />
    </Suspense>
  );
}
