import type { Metadata } from "next";
import { PeopleSettings } from "@/features/settings/settings-screen";

export const metadata: Metadata = { title: "People" };

export default function PeopleSettingsPage() {
  return <PeopleSettings />;
}
