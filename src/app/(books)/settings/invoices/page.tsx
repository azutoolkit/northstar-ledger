import type { Metadata } from "next";
import { InvoiceSettings } from "@/features/settings/settings-screen";

export const metadata: Metadata = { title: "Invoice settings" };

export default function InvoiceSettingsPage() {
  return <InvoiceSettings />;
}
