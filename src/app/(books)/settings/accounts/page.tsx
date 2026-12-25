import type { Metadata } from "next";
import { AccountsScreen } from "@/features/settings/accounts-screen";

export const metadata: Metadata = { title: "Accounts" };

export default function AccountsPage() {
  return <AccountsScreen />;
}
