"use client";

import { useQuery } from "@tanstack/react-query";
import { useSession } from "./session";
import { BOOKS_KEY } from "./use-ledger";

/** Part of the books, so it is read again after every command. */
export function useActivity() {
  const { client, actor } = useSession();
  const { data, isError, refetch } = useQuery({ queryKey: [...BOOKS_KEY, "activity", actor.id], queryFn: () => client.activity(actor.id) });
  return { months: data, isFailed: isError && !data, reload: () => void refetch() };
}
