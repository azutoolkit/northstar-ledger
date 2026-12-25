import { OctagonAlert } from "lucide-react";
import type { Ref } from "react";
import { type Proposal, isCredit } from "@/ledger/books";
import type { Cents } from "@/ledger/money";
import type { HardStop } from "@/ledger/policy";
import { age, dateTime } from "@/features/shared/format";
import { Money } from "@/features/shared/money";
import { cx } from "@/ui/cx";

function reasonFor(stop: HardStop): string {
  switch (stop.kind) {
    case "duplicate":
      return "Same number as a bill already in the books";
    case "duplicate_credit":
      return "Same number as a credit already in the books";
    case "bank":
      return stop.onFile ? "Asks for payment to a different bank account" : "New vendor, bank account not confirmed";
    case "period":
      return "Dated in a closed month";
  }
}

interface QueueRowProps {
  readonly ref?: Ref<HTMLButtonElement>;
  readonly vendor: string;
  readonly proposal: Proposal;
  readonly amount: Cents;
  /** Why it is stopped, if it is. */
  readonly stop?: HardStop | undefined;
  /** Set when two people must approve: how many have. */
  readonly approvals?: number | undefined;
  readonly isOpen: boolean;
  readonly onOpen: () => void;
  readonly onFocus: () => void;
}

export function QueueRow({ ref, vendor, proposal, amount, stop, approvals, isOpen, onOpen, onFocus }: QueueRowProps) {
  return (
    <button
      ref={ref}
      type="button"
      onClick={onOpen}
      onFocus={onFocus}
      className={cx(
        "grid w-full grid-cols-[1fr_auto] items-center gap-x-4 rounded-lg px-3 py-3 text-left transition -outline-offset-2 hover:bg-hover focus-visible:bg-hover active:bg-selected sm:grid-cols-[1fr_auto_2.25rem]",
        isOpen && "bg-selected",
      )}
    >
      <span className="min-w-0">
        <span className="flex items-center gap-2">
          <span className="truncate font-medium">{vendor}</span>
          {isCredit(proposal) && <span className="shrink-0 rounded-full border border-line-strong px-2 text-xs text-muted">Credit</span>}
          {approvals !== undefined && <span className="shrink-0 rounded-full border border-line-strong px-2 text-xs text-muted">{approvals} of 2</span>}
        </span>
        <span className={cx("mt-0.5 flex items-center gap-1.5", stop ? "text-stop" : "text-muted")}>
          {stop && <OctagonAlert aria-label="Stopped" className="size-3.5 shrink-0" />}
          <span className="truncate">{stop ? reasonFor(stop) : proposal.summary}</span>
        </span>
      </span>
      <Money amount={amount} className="text-base font-medium" />
      <time dateTime={proposal.receivedAt} title={`Received ${dateTime(proposal.receivedAt)}`} className="hidden text-right text-muted sm:block">
        {age(proposal.receivedAt)}
      </time>
    </button>
  );
}
