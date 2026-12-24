"use client";

import { useQueryClient } from "@tanstack/react-query";
import { useCallback, useMemo } from "react";
import { type Result, fail, ok } from "@/ledger/result";
import { Refused, type WorkClient } from "./client";
import { useSampleSession } from "./sample-session";
import { BOOKS_KEY } from "./use-ledger";

type Asking<T> = (work: WorkClient, by: { readonly key: string; readonly actorId: string }) => Promise<T>;

/** Asks the server for work that shows its result later. Null when the browser keeps the books: nobody would do it. */
export function useWork() {
  const { client, actor } = useSampleSession();
  const queries = useQueryClient();
  const { work } = client;

  const ask = useCallback(
    async <T>(asking: Asking<T>): Promise<Result<T>> => {
      if (!work) return fail("wrong_state", "This needs the server.");
      const by = { key: crypto.randomUUID(), actorId: actor.id };
      try {
        const answer = await asking(work, by);
        await queries.invalidateQueries({ queryKey: BOOKS_KEY });
        return ok(answer);
      } catch (error) {
        return fail("wrong_state", error instanceof Refused ? error.message : "That was not sent. The ledger could not be reached.");
      }
    },
    [work, actor.id, queries],
  );

  return useMemo(() => (work ? { ask } : null), [work, ask]);
}
