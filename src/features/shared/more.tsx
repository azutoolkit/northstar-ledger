"use client";

import { useEffect, useRef } from "react";
import type { HistoryState } from "@/data/use-ledger";
import { Button } from "@/ui/button";
import { EmptyState, SkeletonRows } from "@/ui/states";

/** The next page is asked for this long before the end of the list comes into view. */
const AHEAD = "800px";

/** The end of a list that goes on. It loads by itself on the way down, and the button does the same by hand. */
export function More({ past }: { readonly past: HistoryState }) {
  const { end, hasArrived, isLoading, isFailed, showMore } = past;
  const button = useRef<HTMLDivElement>(null);
  const canLoad = end !== undefined && !isLoading && !isFailed;

  useEffect(() => {
    const element = button.current;
    if (!element || !canLoad) return;
    const observer = new IntersectionObserver(([entry]) => entry?.isIntersecting && showMore(), { rootMargin: AHEAD });
    observer.observe(element);
    return () => observer.disconnect();
  }, [canLoad, end, showMore]);

  if (isFailed) {
    return (
      <EmptyState title={hasArrived ? "The rest could not be loaded" : "This list could not be loaded"} action={<Button onClick={showMore}>Try again</Button>}>
        Check your connection, then try again.
      </EmptyState>
    );
  }
  if (isLoading) return <SkeletonRows label="Loading more" />;
  if (end === undefined) return null;
  return (
    <div ref={button} className="py-6 text-center">
      <Button variant="ghost" onClick={showMore}>Show more</Button>
    </div>
  );
}
