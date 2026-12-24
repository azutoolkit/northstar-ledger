import type { Metadata } from "next";
import { ConnectReturn } from "@/features/settings/connect-return";

/** Where a service sends people back to. The address is registered there, so it does not change. */
export const metadata: Metadata = { title: "Connecting", referrer: "no-referrer", robots: { index: false, follow: false } };

export default function Page() {
  return <ConnectReturn />;
}
