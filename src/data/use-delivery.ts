"use client";

import { useQuery } from "@tanstack/react-query";
import { useSession } from "./session";
import { BOOKS_KEY } from "./use-ledger";

export type { InvoiceMail } from "./client";

/** How often to look whether a mail has left. */
const WHILE_WAITING_MS = 2000;

/** How an invoice reached its customer. Null when only the browser keeps the books: nothing leaves it. */
export function useDelivery(invoiceId: string) {
  const { client, actor } = useSession();
  const { work } = client;
  const { data, isError, refetch } = useQuery({
    // Part of the books, so it is read again after every command.
    queryKey: [...BOOKS_KEY, "delivery", actor.id, invoiceId],
    queryFn: () => work?.delivery(actor.id, invoiceId),
    enabled: work !== undefined,
    refetchInterval: ({ state }) => (state.data?.mails.some((mail) => mail.status === "WAITING") ? WHILE_WAITING_MS : false),
  });
  if (!work) return null;
  return { delivery: data, isFailed: isError && !data, reload: () => void refetch(), pdf: () => work.invoicePdf(actor.id, invoiceId) };
}
