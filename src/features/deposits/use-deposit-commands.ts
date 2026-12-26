"use client";

import { useCallback, useMemo } from "react";
import { useLedger } from "@/data/use-ledger";
import type { DepositCommand } from "@/ledger/deposits";
import { invoiceLabel } from "@/ledger/invoices";
import { formatMoney } from "@/ledger/money";
import { useToasts } from "@/ui/toast";

/** Runs a command on a customer's deposit and says what happened. Answers whether it went through. */
export function useDepositCommands() {
  const { run } = useLedger();
  const { show } = useToasts();

  const send = useCallback(
    function send(command: DepositCommand): boolean {
      const result = run(command);
      if (!result.ok) {
        show({ text: result.error.message, tone: "problem" });
        return false;
      }
      if (result.value.kind !== "deposit") return true;
      const { did, deposit, invoice } = result.value;
      const used = deposit.uses.at(-1);
      if (did === "take_back_deposit_use" || !used) {
        show({ text: `Taken back. ${invoiceLabel(invoice)} is owed as before.` });
        return true;
      }
      show({
        text: `Used ${formatMoney(used.amount)} on ${invoiceLabel(invoice).toLowerCase()}`,
        action: { label: "Undo", shortcut: "Z", run: () => void send({ type: "take_back_deposit_use", depositId: deposit.id, revision: deposit.revision, useId: used.id }) },
      });
      return true;
    },
    [run, show],
  );

  return useMemo(() => ({ send }), [send]);
}
