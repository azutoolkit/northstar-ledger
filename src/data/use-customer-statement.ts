"use client";

import { keepPreviousData, useQuery } from "@tanstack/react-query";
import type { StatementOf } from "./client";
import { useSession } from "./session";
import { BOOKS_KEY } from "./use-ledger";

/** Part of the books, so it is read again after every command. The days before stay until the next ones are there. */
export function useCustomerStatement({ customerId, from, to }: StatementOf, isWanted: boolean) {
  const { client, actor } = useSession();
  const { data, isError, refetch } = useQuery({
    queryKey: [...BOOKS_KEY, "statement", actor.id, customerId, from, to],
    queryFn: () => client.customerStatement(actor.id, { customerId, from, to }),
    placeholderData: keepPreviousData, enabled: isWanted,
  });
  return { statement: data, isFailed: isError && !data, reload: () => void refetch() };
}
