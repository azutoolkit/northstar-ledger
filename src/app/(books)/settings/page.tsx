import type { Metadata } from "next";
import { GeneralSettings } from "@/features/settings/settings-screen";

export const metadata: Metadata = { title: "Settings" };

export default function GeneralSettingsPage() {
  return <GeneralSettings />;
}
