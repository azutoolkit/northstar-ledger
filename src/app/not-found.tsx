import Link from "next/link";
import { EmptyState } from "@/ui/states";

export default function NotFound() {
  return (
    <main className="pt-24">
      <EmptyState heading="h1" title="There is no page here" action={<Link href="/" className="inline-flex h-9 items-center rounded-lg border border-line-strong bg-surface px-3 font-medium transition hover:bg-selected">Go to the queue</Link>}>
        The address may be mistyped.
      </EmptyState>
    </main>
  );
}
