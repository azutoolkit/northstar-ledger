"use client";

import { useCallback, useMemo } from "react";
import { useWork } from "@/data/use-work";
import { type FileToSend, useSendingFiles } from "@/features/shared/use-sending-files";
import type { IncomingDocument } from "@/ledger/books";
import { fail } from "@/ledger/result";

/** Sends bills to be read. Null when nobody could read them. */
export function useIncomingBills() {
  const work = useWork();
  const send = useCallback(
    async (file: FileToSend) => (work ? work.ask((client, by) => client.addBill({ ...by, ...file })) : fail("wrong_state", "This needs the server.")),
    [work],
  );
  const { sending, add, complain } = useSendingFiles(send);

  const decide = useCallback(
    async (document: IncomingDocument, what: "retry" | "dismiss") => {
      const done = await work?.ask((client, by) => client.decideOnDocument({ ...by, documentId: document.id, what }));
      if (done && !done.ok) complain(done.error.message);
    },
    [work, complain],
  );

  return useMemo(() => (work ? { sending, add, decide } : null), [work, sending, add, decide]);
}
