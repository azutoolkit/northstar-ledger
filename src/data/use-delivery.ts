"use client";

import { useQuery } from "@tanstack/react-query";
import type { SentDocument } from "./client";
import { useSession } from "./session";
import { BOOKS_KEY } from "./use-ledger";

export type { CustomerMail, SentDocument } from "./client";

/** How often to look whether a mail has left. */
const WHILE_WAITING_MS = 2000;

/** How an invoice or a deposit request reached its customer. Null when only the browser keeps the books: nothing leaves it. */
export function useDelivery(document: SentDocument) {
  const { client, actor } = useSession();
  const { work } = client;
  const { data, isError, refetch } = useQuery({
    // Part of the books, so it is read again after every command.
    queryKey: [...BOOKS_KEY, "delivery", actor.id, document.kind, document.id],
    queryFn: () => work?.delivery(actor.id, document),
    enabled: work !== undefined,
    refetchInterval: ({ state }) => (state.data?.mails.some((mail) => mail.status === "WAITING") ? WHILE_WAITING_MS : false),
  });
  if (!work) return null;
  return { delivery: data, isFailed: isError && !data, reload: () => void refetch(), pdf: () => work.documentPdf(actor.id, document) };
}
