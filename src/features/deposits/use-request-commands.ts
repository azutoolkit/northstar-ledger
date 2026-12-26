"use client";

import { useCallback } from "react";
import { useLedger } from "@/data/use-ledger";
import { type DepositRequest, type RequestCommand, requestLabel } from "@/ledger/deposit-requests";
import { useToasts } from "@/ui/toast";

/** Runs a command on a deposit request and says what happened. Answers the request as it is then, or null when it was refused. */
export function useRequestCommands() {
  const { run } = useLedger();
  const { show } = useToasts();
  return useCallback(
    (command: RequestCommand): DepositRequest | null => {
      const result = run(command);
      if (!result.ok) show({ text: result.error.message, tone: "problem" });
      if (!result.ok || result.value.kind !== "deposit_request") return null;
      const { did, request } = result.value;
      show({ text: `${requestLabel(request)} is ${did === "request_deposit" ? "ready to send" : "withdrawn"}` });
      return request;
    },
    [run, show],
  );
}
