import type { Metadata } from "next";
import { VendorsScreen } from "@/features/vendors/vendors-screen";

export const metadata: Metadata = { title: "Vendors" };

export default function VendorsPage() {
  return <VendorsScreen />;
}
