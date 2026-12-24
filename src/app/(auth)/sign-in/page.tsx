import type { Metadata } from "next";
import { SignInForm } from "@/features/account/sign-in-form";

export const metadata: Metadata = { title: "Sign in", referrer: "same-origin" };

export default function Page() {
  return <SignInForm />;
}
