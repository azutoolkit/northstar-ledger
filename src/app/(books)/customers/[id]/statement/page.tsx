import type { Metadata } from "next";
import { StatementScreen } from "@/features/customers/statement-screen";

export const metadata: Metadata = { title: "Statement" };

export default async function StatementPage({ params }: { readonly params: Promise<{ readonly id: string }> }) {
  const id = decodeURIComponent((await params).id);
  return <StatementScreen key={id} id={id} />;
}
