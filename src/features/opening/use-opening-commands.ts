"use client";

import { useQueryClient } from "@tanstack/react-query";
import { useState } from "react";
import { OPENING_KEY } from "@/data/use-opening";
import { type Asking, useWork } from "@/data/use-work";
import type { ListedDocument, OpeningBalances } from "@/ledger/opening";
import { useToasts } from "@/ui/toast";

/** One at a time. What went wrong is said as the ledger said it. */
export function useOpeningCommands() {
  const work = useWork();
  const queries = useQueryClient();
  const { show } = useToasts();
  const [busy, setBusy] = useState(false);

  const ask = async <T>(asking: Asking<T>, said?: string): Promise<T | null> => {
    if (!work || busy) return null;
    setBusy(true);
    const answer = await work.ask(asking);
    setBusy(false);
    if (!answer.ok) {
      show({ text: answer.error.message, tone: "problem" });
      return null;
    }
    if (said) {
      await queries.invalidateQueries({ queryKey: OPENING_KEY });
      show({ text: said });
    }
    return answer.value;
  };

  return {
    busy,
    post: (opening: OpeningBalances) => ask((client, by) => client.postOpening({ ...by, opening }), "Opening balances are in the books"),
    takeBack: () => ask((client, by) => client.takeBackOpening(by), "Opening balances were taken back"),
    readList: (content: string): Promise<readonly ListedDocument[] | null> => ask((client, by) => client.readDocumentList({ ...by, content })),
  };
}
