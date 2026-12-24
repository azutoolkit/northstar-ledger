import type { Metadata } from "next";
import { Suspense } from "react";
import { InvoicesScreen } from "@/features/invoices/invoices-screen";

export const metadata: Metadata = { title: "Invoices" };

export default function InvoicesPage() {
  return (
    <Suspense>
      <InvoicesScreen />
    </Suspense>
  );
}
