import type { ReactNode } from "react";
import { cx } from "./cx";

export function Skeleton({ className }: { readonly className?: string }) {
  return <span aria-hidden className={cx("breathe block h-3.5 rounded bg-selected", className)} />;
}

const WIDTHS = ["w-40", "w-52", "w-36", "w-48", "w-44", "w-32"] as const;

/** Rows the size of the real ones, so nothing moves when they arrive. */
export function SkeletonRows({ label }: { readonly label: string }) {
  return (
    <div role="status" aria-label={label} className="divide-y border-y">
      {WIDTHS.map((width) => (
        <div key={width} className="flex h-16 items-center justify-between px-3">
          <div className="space-y-2">
            <Skeleton className={width} />
            <Skeleton className="h-3 w-24" />
          </div>
          <Skeleton className="w-20" />
        </div>
      ))}
    </div>
  );
}

interface EmptyStateProps {
  readonly title: string;
  readonly children: ReactNode;
  readonly action?: ReactNode;
  /** "h1" when this is the whole page. */
  readonly heading?: "h1" | "h2";
}

export function EmptyState({ title, children, action, heading: Heading = "h2" }: EmptyStateProps) {
  return (
    <div className="flex flex-col items-center px-6 py-20 text-center">
      <Heading className="text-base font-semibold tracking-tight">{title}</Heading>
      <p className="mt-1 max-w-xs text-pretty text-muted">{children}</p>
      {action && <div className="mt-5">{action}</div>}
    </div>
  );
}
