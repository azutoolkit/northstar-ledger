"use client";

import { useCallback, useEffect, useMemo, useRef } from "react";
import { useLedger } from "@/data/use-ledger";
import { type Proposal, type ProposalTerms, vendorName } from "@/ledger/books";
import type { Outcome } from "@/ledger/commands";
import { formatMoney } from "@/ledger/money";
import type { Result } from "@/ledger/result";
import { useToasts } from "@/ui/toast";

export interface ApprovalExtras {
  readonly terms?: ProposalTerms;
  readonly bankVerified?: boolean;
}

/** Runs a decision and says what happened, with a way back. */
export function useDecisions() {
  const { books, run } = useLedger();
  const { show } = useToasts();
  // A toast outlives the render that made it, and its Undo must act on the books as they are by then.
  const latestRun = useRef(run);
  useEffect(() => {
    latestRun.current = run;
  }, [run]);

  const refuse = useCallback((message: string) => show({ text: message, tone: "problem" }), [show]);

  const undo = useCallback(
    (proposal: Proposal) => {
      const result = latestRun.current({ type: "undo", proposalId: proposal.id, revision: proposal.revision });
      if (!result.ok) return refuse(result.error.message);
      const { value } = result;
      const reversed = value.kind === "reopened" && value.reversal;
      show({ text: reversed ? `Back in the queue. Entry ${reversed.number} reverses the posting.` : "Back in the queue." });
    },
    [refuse, show],
  );

  const announce = useCallback(
    (outcome: Outcome) => {
      if (outcome.kind === "reversed" || outcome.kind === "reopened") return;
      const { proposal } = outcome;
      const name = books ? vendorName(books, proposal.vendorId) : "Bill";
      const text = {
        posted: `Posted ${formatMoney(proposal.amount)} to ${name}`,
        awaiting_second: `Approved. ${name} needs one more person.`,
        rejected: `Rejected ${name}`,
      }[outcome.kind];
      show({ text, action: { label: "Undo", shortcut: "Z", run: () => undo(proposal) } });
    },
    [books, show, undo],
  );

  const settle = useCallback(
    (result: Result<Outcome>): Result<Outcome> => {
      if (result.ok) announce(result.value);
      return result;
    },
    [announce],
  );

  const approve = useCallback(
    (proposal: Proposal, extras: ApprovalExtras = {}) =>
      settle(run({ type: "approve", proposalId: proposal.id, revision: proposal.revision, ...extras })),
    [run, settle],
  );
  const reject = useCallback(
    (proposal: Proposal, reason: string) =>
      settle(run({ type: "reject", proposalId: proposal.id, revision: proposal.revision, reason })),
    [run, settle],
  );

  return useMemo(() => ({ approve, reject, undo, refuse }), [approve, reject, undo, refuse]);
}
