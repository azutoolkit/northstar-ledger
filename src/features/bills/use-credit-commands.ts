"use client";

import { useCallback, useMemo } from "react";
import { useLedger } from "@/data/use-ledger";
import { vendorName } from "@/ledger/books";
import type { Command } from "@/ledger/commands";
import { formatMoney } from "@/ledger/money";
import type { VendorCreditCommand } from "@/ledger/vendor-credits";
import { useToasts } from "@/ui/toast";

/** Runs a command on a vendor's credit and says what happened. Answers whether it went through. */
export function useCreditCommands() {
  const { books, run } = useLedger();
  const { show } = useToasts();

  const send = useCallback(
    (command: VendorCreditCommand): boolean => {
      const undo = (back: Command, text: string) => ({
        label: "Undo", shortcut: "Z",
        run: () => {
          const undone = run(back);
          show(undone.ok ? { text } : { text: undone.error.message, tone: "problem" });
        },
      });
      const result = run(command);
      if (!result.ok) {
        show({ text: result.error.message, tone: "problem" });
        return false;
      }
      if (result.value.kind !== "vendor_credit" || !books) return true;
      const { credit, bill, entry } = result.value;
      const used = credit.uses.at(-1);
      if (command.type === "record_vendor_credit" && entry) {
        show({ text: `Recorded a credit of ${formatMoney(credit.amount)} from ${vendorName(books, credit.vendorId)}`, action: undo({ type: "reverse", entryId: entry.id }, "Credit taken back.") });
      } else if (command.type === "use_vendor_credit" && used && bill) {
        show({
          text: `Used ${formatMoney(used.amount)} on bill ${bill.number}`,
          action: undo({ type: "take_back_credit_use", creditId: credit.id, revision: credit.revision, useId: used.id }, `Bill ${bill.number} is owed as before.`),
        });
      } else {
        show({ text: `Credit ${credit.number} can be used again.` });
      }
      return true;
    },
    [books, run, show],
  );

  return useMemo(() => ({ send }), [send]);
}
