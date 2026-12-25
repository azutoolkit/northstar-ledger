"use client";

import { keepPreviousData, useQuery } from "@tanstack/react-query";
import type { AgingSide } from "@/ledger/aging";
import type { IsoDate } from "@/ledger/calendar";
import { useSession } from "./session";
import { BOOKS_KEY } from "./use-ledger";

/** Part of the books, so it is read again after every command. The day before stays until the next one is there. */
export function useAging(side: AgingSide, on: IsoDate) {
  const { client, actor } = useSession();
  const { data, isError, refetch } = useQuery({ queryKey: [...BOOKS_KEY, "aging", actor.id, side, on], queryFn: () => client.aging(actor.id, side, on), placeholderData: keepPreviousData });
  return { aging: data, isFailed: isError && !data, reload: () => void refetch() };
}
