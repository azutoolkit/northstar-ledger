import type { ReactNode } from "react";
import { DrawerLayout } from "@/ui/sheet";
import { EmptyState, SkeletonRows } from "@/ui/states";

interface MissingProps {
  readonly state: "ready" | "loading" | "failed";
  /** "This bill does not exist" */
  readonly title: string;
  readonly children?: ReactNode;
}

/** What a drawer shows while its document is on the way, or when there is none. */
export function Missing({ state, title, children = "The link may come from other sample data." }: MissingProps) {
  if (state === "loading") {
    return (
      <DrawerLayout title="Loading">
        <SkeletonRows label="Loading" />
      </DrawerLayout>
    );
  }
  return (
    <DrawerLayout title={state === "failed" ? "Not loaded" : "Not found"}>
      {state === "failed" ? (
        <EmptyState title="The ledger could not be reached">Close this and open it again.</EmptyState>
      ) : (
        <EmptyState title={title}>{children}</EmptyState>
      )}
    </DrawerLayout>
  );
}
