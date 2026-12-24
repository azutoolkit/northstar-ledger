"use client";

import { useCallback, useMemo } from "react";
import { useLedger } from "@/data/use-ledger";
import { cents, formatMoney } from "@/ledger/money";
import type { BankCommand } from "@/ledger/reconciling";
import { useToasts } from "@/ui/toast";

/** Runs a bank command and says what happened. Answers whether it went through. */
export function useBankCommands() {
  const { run } = useLedger();
  const { show } = useToasts();

  const send = useCallback(
    function send(command: BankCommand): boolean {
      const result = run(command);
      if (!result.ok) {
        show({ text: result.error.message, tone: "problem" });
        return false;
      }
      if (result.value.kind !== "bank") return true;
      const { did, line } = result.value;
      const amount = formatMoney(cents(Math.abs(line.amount)));
      if (did === "unmatch_bank_line") {
        show({ text: `Match undone. ${amount} is waiting again.` });
        return true;
      }
      show({
        text: `Matched ${amount}, ${line.description}`,
        action: { label: "Undo", shortcut: "Z", run: () => void send({ type: "unmatch_bank_line", lineId: line.id, revision: line.revision }) },
      });
      return true;
    },
    [run, show],
  );

  return useMemo(() => ({ send }), [send]);
}
