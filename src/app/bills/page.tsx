import type { Metadata } from "next";
import { Suspense } from "react";
import { BillsScreen } from "@/features/bills/bills-screen";

export const metadata: Metadata = { title: "Bills" };

export default function BillsPage() {
  return (
    <Suspense>
      <BillsScreen />
    </Suspense>
  );
}
