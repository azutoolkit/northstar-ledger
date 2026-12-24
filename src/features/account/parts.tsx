import Link from "next/link";
import type { ReactNode } from "react";
import type { Problem } from "./use-asking";

/** Matches the server, which has the last word. */
export const SHORTEST_PASSWORD = 12;

export function Intro({ title, children }: { readonly title: string; readonly children?: ReactNode }) {
  return (
    <header className="mb-6">
      <h1 className="text-title font-semibold tracking-tight">{title}</h1>
      {children && <p className="mt-1.5 text-pretty text-muted">{children}</p>}
    </header>
  );
}

export function Trouble({ problem }: { readonly problem: Problem | null }) {
  return (
    <p role="alert" className="text-pretty text-stop empty:hidden">
      {problem?.message}
    </p>
  );
}

export function QuietLink({ href, children }: { readonly href: string; readonly children: ReactNode }) {
  return (
    <Link href={href} className="inline-flex h-9 items-center rounded text-muted underline decoration-line-strong underline-offset-4 transition hover:text-ink">
      {children}
    </Link>
  );
}
