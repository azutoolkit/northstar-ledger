import type { Metadata } from "next";
import { ChoosePasswordForm } from "@/features/account/choose-password-form";

export const metadata: Metadata = { title: "Choose a password", referrer: "same-origin" };

export default function Page() {
  return <ChoosePasswordForm />;
}
