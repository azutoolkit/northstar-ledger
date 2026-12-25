import type { Metadata } from "next";
import { CustomerScreen } from "@/features/customers/customer-screen";

export const metadata: Metadata = { title: "Customer" };

export default async function CustomerPage({ params }: { readonly params: Promise<{ readonly id: string }> }) {
  const id = decodeURIComponent((await params).id);
  return <CustomerScreen key={id} id={id} />;
}
