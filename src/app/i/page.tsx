import type { Metadata } from "next";
import { SharedInvoicePage } from "@/features/invoices/shared-invoice";

export const metadata: Metadata = { title: { absolute: "Invoice" }, description: null, robots: { index: false, follow: false }, referrer: "no-referrer" };

export default function Page() {
  return <SharedInvoicePage />;
}
