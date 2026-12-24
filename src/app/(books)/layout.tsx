import type { ReactNode } from "react";
import { AppShell } from "@/features/shell/app-shell";

export default function BooksLayout({ children }: { readonly children: ReactNode }) {
  return <AppShell>{children}</AppShell>;
}
