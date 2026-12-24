"use client";

import Link from "next/link";
import { useSession } from "@/data/session";
import type { Books } from "@/ledger/books";
import { EmptyState } from "@/ui/states";
import { BUTTON_LINK } from "./link-style";

/** True for an owner whose books have no entry yet, where the server can bring along what came before. */
export function useMayBeginBooks(books: Books): boolean {
  const { actor, client } = useSession();
  return books.lastEntry === 0 && actor.access === "OWNER" && client.work !== undefined;
}

export function EmptyBooks() {
  return (
    <EmptyState title="Your books are empty" action={<Link href="/opening" className={BUTTON_LINK}>Bring opening balances</Link>}>
      Start with what the company has and owes. Or add a bill, and it appears in the queue.
    </EmptyState>
  );
}
