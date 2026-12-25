"use client";

import { useIsMutating, useQuery } from "@tanstack/react-query";
import { Refused, type SalesDocuments } from "./client";
import { useSession } from "./session";
import { BOOKS_KEY } from "./use-ledger";

export type { SalesDocument, SalesDocumentRead, SalesPayment } from "./client";

/** How often to look whether a file has been read. */
const WHILE_READING_MS = 1500;
const NONE: SalesDocuments = { canRead: false, documents: [] };

/** The contracts and invoices somebody uploaded to be billed. None when only the browser keeps the books. */
export function useSalesDocuments(): SalesDocuments {
  const { client, actor } = useSession();
  const { work } = client;
  const { data } = useQuery({
    // Part of the books, so it is read again after every command.
    queryKey: [...BOOKS_KEY, "sales-documents", actor.id],
    queryFn: () => work?.salesDocuments(actor.id),
    enabled: work !== undefined,
    refetchInterval: ({ state }) => (state.data?.documents.some(({ status }) => status === "RECEIVED") ? WHILE_READING_MS : false),
  });
  return data ?? NONE;
}

/** What one of them says. */
export function useSalesDocument(id: string) {
  const { client, actor } = useSession();
  const { work } = client;
  const { data, error, isPending } = useQuery({
    queryKey: [...BOOKS_KEY, "sales-document", actor.id, id],
    queryFn: () => work?.salesDocument(actor.id, id),
    enabled: work !== undefined,
  });
  const state = work && isPending ? "loading" : error && !(error instanceof Refused) ? "failed" : "ready";
  return { read: data, state } as const;
}

/** Whether a command is still on its way, so the server may not know yet what the screen shows. */
export const useIsSaving = (): boolean => useIsMutating() > 0;
