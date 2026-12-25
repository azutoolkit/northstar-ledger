import type { Metadata } from "next";
import { Suspense } from "react";
import { AgingScreen } from "@/features/reports/aging-screen";

export const metadata: Metadata = { title: "Aging" };

export default function AgingPage() {
  return (
    <Suspense>
      <AgingScreen />
    </Suspense>
  );
}
