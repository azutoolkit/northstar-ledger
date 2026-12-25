"use client";

import { useCallback } from "react";
import { useLedger } from "@/data/use-ledger";
import type { PaymentCommand, PaymentOutcome } from "@/ledger/releasing";
import { useToasts } from "@/ui/toast";

function sentence({ did, run: { number, status } }: PaymentOutcome): string | null {
  switch (did) {
    case "prepare_payments":
      return null;
    case "release_payments":
      return status === "RELEASED" ? `Payment ${number} released` : `You released payment ${number}. It needs a second person.`;
    case "cancel_payments":
      return status === "SENT" ? `The rest of payment ${number} is called off` : `Payment ${number} cancelled. Its bills can be paid again.`;
    case "confirm_file":
      return `Payment ${number} was sent. Its bills are paid.`;
  }
}

/** Runs a command on a payment and says what happened. Answers whether it went through. */
export function usePaymentCommands() {
  const { run } = useLedger();
  const { show } = useToasts();
  return useCallback(
    (command: PaymentCommand, code?: string): boolean => {
      const result = run(command, code);
      if (!result.ok) {
        show({ text: result.error.message, tone: "problem" });
        return false;
      }
      // Whether a code is right is not known here, so nothing is claimed before the server has said so.
      const text = !code && result.value.kind === "payments" ? sentence(result.value) : null;
      if (text) show({ text });
      return true;
    },
    [run, show],
  );
}
