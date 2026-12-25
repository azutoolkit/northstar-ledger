import type { Metadata } from "next";
import { AccountSettings } from "@/features/settings/settings-screen";

export const metadata: Metadata = { title: "Your account" };

export default function AccountSettingsPage() {
  return <AccountSettings />;
}
