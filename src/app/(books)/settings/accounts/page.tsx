import { redirect } from "next/navigation";

/** Where the accounts were before they had a place of their own. */
export default function AccountsWereHere() {
  redirect("/accounts");
}
