"use client";

import { skipToken, useQuery } from "@tanstack/react-query";
import type { Delivery, SentDocument, StatementOf } from "./client";
import { useSession } from "./session";
import { BOOKS_KEY } from "./use-ledger";

export type { CustomerMail, SentDocument } from "./client";

/** How often to look whether a mail has left. */
const WHILE_WAITING_MS = 2000;
const untilSent = ({ state }: { readonly state: { readonly data: Delivery | undefined } }): number | false => (state.data?.mails.some(({ status }) => status === "WAITING") ? WHILE_WAITING_MS : false);

/** How an invoice or a deposit request reached its customer. Null when only the browser keeps the books: nothing leaves it. */
export function useDelivery(document: SentDocument) {
  const { client, actor } = useSession();
  const { work } = client;
  const { data, isError, refetch } = useQuery({
    // Part of the books, so it is read again after every command.
    queryKey: [...BOOKS_KEY, "delivery", actor.id, document.kind, document.id],
    queryFn: work ? () => work.delivery(actor.id, document) : skipToken,
    refetchInterval: untilSent,
  });
  if (!work) return null;
  return { delivery: data, isFailed: isError && !data, reload: () => void refetch(), pdf: () => work.documentPdf(actor.id, document) };
}

/** The mails a customer got statements with, and the PDF of one. Null when only the browser keeps the books. */
export function useStatementDelivery(statement: StatementOf) {
  const { client, actor } = useSession();
  const { work } = client;
  const { customerId } = statement;
  const { data } = useQuery({ queryKey: [...BOOKS_KEY, "statements-sent", actor.id, customerId], queryFn: work ? () => work.statementDelivery(actor.id, customerId) : skipToken, refetchInterval: untilSent });
  return work ? { delivery: data, pdf: () => work.statementPdf(actor.id, statement) } : null;
}
