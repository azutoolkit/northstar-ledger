import type { Metadata } from "next";
import { OpeningScreen } from "@/features/opening/opening-screen";

export const metadata: Metadata = { title: "Opening balances" };

export default function OpeningPage() {
  return <OpeningScreen />;
}
