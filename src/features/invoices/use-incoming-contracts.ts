"use client";

import { useCallback, useMemo } from "react";
import { type SalesDocument, useSalesDocuments } from "@/data/use-sales-documents";
import { useWork } from "@/data/use-work";
import { type FileToSend, useSendingFiles } from "@/features/shared/use-sending-files";
import { fail } from "@/ledger/result";

const hasMore = ({ status, listed, billed }: SalesDocument): boolean => status === "READY" && billed.length < listed;

/** Contracts and invoices on their way to becoming drafts. `onKnown` opens a file that was read before. */
export function useIncomingContracts(onKnown: (documentId: string) => void) {
  const work = useWork();
  const { canRead, documents } = useSalesDocuments();
  const send = useCallback(
    async (file: FileToSend) => {
      if (!work) return fail("wrong_state", "This needs the server.");
      const sent = await work.ask((client, by) => client.addSalesDocument({ ...by, ...file }));
      if (sent.ok && sent.value.status === "READY") onKnown(sent.value.id);
      return sent;
    },
    [work, onKnown],
  );
  const { sending, add, complain } = useSendingFiles(send);

  const decide = useCallback(
    async (document: SalesDocument, what: "retry" | "dismiss") => {
      const done = await work?.ask((client, by) => client.decideOnSalesDocument({ ...by, documentId: document.id, what }));
      if (done && !done.ok) complain(done.error.message);
    },
    [work, complain],
  );

  return useMemo(
    () => ({
      sending,
      /** Those that still need somebody. Once every payment is on an invoice, a file has nothing more to say. */
      files: documents.filter((document) => document.status === "RECEIVED" || document.status === "FAILED" || hasMore(document)),
      ready: documents.filter(hasMore),
      /** Missing for somebody who may only look, and where nobody could read a file. */
      add: work && canRead ? add : undefined,
      decide: work ? decide : undefined,
    }),
    [work, canRead, documents, sending, add, decide],
  );
}

export type IncomingContractsState = ReturnType<typeof useIncomingContracts>;
