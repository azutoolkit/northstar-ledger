import type { Metadata } from "next";
import { Suspense } from "react";
import { BankScreen } from "@/features/bank/bank-screen";

export const metadata: Metadata = { title: "Bank" };

export default function BankPage() {
  return (
    <Suspense>
      <BankScreen />
    </Suspense>
  );
}
