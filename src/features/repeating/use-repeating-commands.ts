"use client";

import { useCallback } from "react";
import { useLedger } from "@/data/use-ledger";
import { customerName } from "@/ledger/books";
import { type RepeatingCommand, repeatingStatus } from "@/ledger/repeating";
import { mediumDate } from "@/features/shared/format";
import { useToasts } from "@/ui/toast";

/** Runs a command on a repeating invoice and says what happened. Answers whether it went through. */
export function useRepeatingCommands() {
  const { books, run } = useLedger();
  const { show } = useToasts();
  return useCallback(
    (command: RepeatingCommand): boolean => {
      const result = run(command);
      if (!result.ok) show({ text: result.error.message, tone: "problem" });
      if (!result.ok || !books || result.value.kind !== "repeating_invoice") return result.ok;
      const { repeating } = result.value;
      const name = customerName(books, repeating.customerId);
      show({ text: repeating.nextOn ? `Next invoice for ${name} on ${mediumDate(repeating.nextOn)}` : `Repeating invoice for ${name}: ${repeatingStatus(repeating).toLowerCase()}` });
      return true;
    },
    [books, run, show],
  );
}
