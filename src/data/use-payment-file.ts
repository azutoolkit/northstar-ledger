"use client";

import { useCallback } from "react";
import { type Result, fail, ok } from "@/ledger/result";
import { Refused } from "./client";
import { useSession } from "./session";

/** Asks for the file that a released payment brings to the bank. */
export function usePaymentFile() {
  const { client, actor } = useSession();
  return useCallback(
    async (runId: string): Promise<Result<string>> => {
      try {
        return ok(await client.paymentFile(actor.id, runId));
      } catch (error) {
        return fail("wrong_state", error instanceof Refused ? error.message : "The file could not be loaded.");
      }
    },
    [client, actor.id],
  );
}
