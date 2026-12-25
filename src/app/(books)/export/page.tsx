import type { Metadata } from "next";
import { ExportScreen } from "@/features/export/export-screen";

export const metadata: Metadata = { title: "Accounting export" };

export default function ExportPage() {
  return <ExportScreen />;
}
