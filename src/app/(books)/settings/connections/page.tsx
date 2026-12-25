import type { Metadata } from "next";
import { ConnectionSettings } from "@/features/settings/settings-screen";

export const metadata: Metadata = { title: "Connections" };

export default function ConnectionSettingsPage() {
  return <ConnectionSettings />;
}
