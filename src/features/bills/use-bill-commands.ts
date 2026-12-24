"use client";

import { useCallback, useMemo } from "react";
import { useLedger } from "@/data/use-ledger";
import { vendorName } from "@/ledger/books";
import { formatMoney } from "@/ledger/money";
import type { BillCommand } from "@/ledger/paying";
import { useToasts } from "@/ui/toast";

/** Runs a command on a bill and says what happened. Answers whether it went through. */
export function useBillCommands() {
  const { books, run } = useLedger();
  const { show } = useToasts();

  const send = useCallback(
    function send(command: BillCommand): boolean {
      const result = run(command);
      if (!result.ok) {
        show({ text: result.error.message, tone: "problem" });
        return false;
      }
      if (result.value.kind !== "bill" || !books) return true;
      const { did, bill, payment } = result.value;
      if (did === "reverse_bill_payment") {
        show({ text: `Payment taken back. Bill ${bill.number} is owed again.` });
        return true;
      }
      show({
        text: `Recorded ${formatMoney(payment.amount)} to ${vendorName(books, bill.vendorId)}`,
        action: { label: "Undo", shortcut: "Z", run: () => void send({ type: "reverse_bill_payment", billId: bill.id, revision: bill.revision, paymentId: payment.id }) },
      });
      return true;
    },
    [books, run, show],
  );

  return useMemo(() => ({ send }), [send]);
}
