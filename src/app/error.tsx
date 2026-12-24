"use client";

import { Button } from "@/ui/button";
import { EmptyState } from "@/ui/states";

export default function ErrorPage({ reset }: { readonly reset: () => void }) {
  return (
    <div className="pt-24">
      <EmptyState heading="h1" title="This screen stopped working" action={<Button onClick={reset}>Load it again</Button>}>
        Your books were not affected.
      </EmptyState>
    </div>
  );
}
