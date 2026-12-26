import type { Metadata } from "next";
import { Suspense } from "react";
import { TaxScreen } from "@/features/reports/tax-screen";

export const metadata: Metadata = { title: "1099" };

export default function TaxPage() {
  return (
    <Suspense>
      <TaxScreen />
    </Suspense>
  );
}
