import type { Metadata } from "next";
import { ForgotForm } from "@/features/account/forgot-form";

export const metadata: Metadata = { title: "Forgot password", referrer: "same-origin" };

export default function Page() {
  return <ForgotForm />;
}
