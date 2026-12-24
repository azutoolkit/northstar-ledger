import type { ReactNode } from "react";
import { Mark } from "@/ui/mark";

export default function AccountLayout({ children }: { readonly children: ReactNode }) {
  return (
    <main className="mx-auto flex min-h-dvh w-full max-w-sm flex-col px-6 pt-[max(3rem,18vh)] pb-12">
      <p className="mb-10 flex items-center gap-2 text-base font-semibold tracking-tight">
        <Mark />
        Northstar
      </p>
      {children}
    </main>
  );
}
