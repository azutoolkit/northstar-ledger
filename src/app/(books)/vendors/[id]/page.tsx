import type { Metadata } from "next";
import { VendorScreen } from "@/features/vendors/vendor-screen";

export const metadata: Metadata = { title: "Vendor" };

export default async function VendorPage({ params }: { readonly params: Promise<{ readonly id: string }> }) {
  const id = decodeURIComponent((await params).id);
  return <VendorScreen key={id} id={id} />;
}
