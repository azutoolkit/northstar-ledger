import type { Metadata } from "next";
import { Suspense } from "react";
import { PaymentsScreen } from "@/features/payments/payments-screen";

export const metadata: Metadata = { title: "Payments" };

export default function PaymentsPage() {
  return (
    <Suspense>
      <PaymentsScreen />
    </Suspense>
  );
}
