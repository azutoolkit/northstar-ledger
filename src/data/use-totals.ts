"use client";

import { useQuery } from "@tanstack/react-query";
import type { Span } from "@/ledger/spans";
import { useSession } from "./session";
import { BOOKS_KEY } from "./use-ledger";

/** Part of the books, so it is read again after every command. Without a span there is nothing to read. */
export function useTotals(span: Span | undefined) {
  const { client, actor } = useSession();
  const { from, to } = span ?? {};
  const { data, isError, refetch } = useQuery({
    queryKey: [...BOOKS_KEY, "totals", actor.id, from, to],
    queryFn: () => (from && to ? client.totals(actor.id, from, to) : null),
    enabled: span !== undefined,
  });
  return { totals: data ?? undefined, isFailed: isError && !data, reload: () => void refetch() };
}
