import type { Metadata } from "next";
import { Suspense } from "react";
import { CloseScreen } from "@/features/close/close-screen";

export const metadata: Metadata = { title: "Close" };

export default function ClosePage() {
  return (
    <Suspense>
      <CloseScreen />
    </Suspense>
  );
}
