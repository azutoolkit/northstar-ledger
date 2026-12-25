"use client";

import { motion } from "motion/react";
import { useChart } from "@/data/use-ledger";
import { accountName } from "@/ledger/accounts";
import { type JournalLine, checkLines, totalCredit, totalDebit } from "@/ledger/journal";
import { SETTLE } from "@/ui/motion";
import { Money } from "./money";

interface JournalPreviewProps {
  readonly lines: readonly JournalLine[];
  readonly caption: string;
}

/**
 * The entry as an accountant would rule it: two columns, closed by a double line once they agree. The line is the
 * proof, so it is drawn only when the entry balances.
 */
export function JournalPreview({ lines, caption }: JournalPreviewProps) {
  const accounts = useChart();
  const balanced = checkLines(lines).ok;
  return (
    <table className="w-full border-separate border-spacing-0">
      <caption className="sr-only">{caption}</caption>
      <thead>
        <tr className="text-left text-muted">
          <th scope="col" className="border-b pb-2 font-normal">Account</th>
          <th scope="col" className="w-26 border-b pb-2 text-right font-normal">Debit</th>
          <th scope="col" className="w-26 border-b pb-2 text-right font-normal">Credit</th>
        </tr>
      </thead>
      <tbody>
        {lines.map((line) => {
          const code = line.account;
          return (
            <tr key={`${code}-${line.debit > 0 ? "debit" : "credit"}`}>
              <th scope="row" className="py-2 pr-3 text-left font-normal">
                <span className="figures mr-2 hidden text-muted sm:inline">{code}</span>
                {accountName(accounts, code)}
              </th>
              <td className="py-2 text-right">{line.debit > 0 && <Money amount={line.debit} />}</td>
              <td className="py-2 text-right">{line.credit > 0 && <Money amount={line.credit} />}</td>
            </tr>
          );
        })}
      </tbody>
      <tfoot>
        <tr>
          <th scope="row" className="border-t pt-2.5 text-left font-normal text-muted" aria-live="polite">
            {balanced ? "Balanced" : "Not balanced yet"}
          </th>
          {[totalDebit(lines), totalCredit(lines)].map((total, column) => (
            <td key={column === 0 ? "debit" : "credit"} className="border-t pt-2.5 pl-4 text-right">
              <span className="relative inline-block pb-1.5 font-medium">
                <Money amount={total} />
                <motion.span
                  aria-hidden
                  className="absolute inset-x-0 bottom-0 h-[3px] border-y border-accent"
                  style={{ originX: column === 0 ? 0 : 1 }}
                  initial={{ scaleX: 0, opacity: 0 }}
                  animate={{ scaleX: balanced ? 1 : 0, opacity: balanced ? 1 : 0 }}
                  transition={{ ...SETTLE, duration: 0.45, delay: balanced ? 0.12 : 0 }}
                />
              </span>
            </td>
          ))}
        </tr>
      </tfoot>
    </table>
  );
}
