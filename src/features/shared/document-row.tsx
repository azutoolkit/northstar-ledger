import type { ReactNode, Ref } from "react";
import type { Cents } from "@/ledger/money";
import { cx } from "@/ui/cx";
import { Money } from "./money";

interface DocumentRowProps {
  readonly ref: Ref<HTMLButtonElement>;
  readonly title: string;
  readonly detail: string;
  readonly amount: Cents;
  readonly status: ReactNode;
  /** No longer counts, so it is crossed out. */
  readonly voided: boolean;
  readonly isOpen: boolean;
  readonly onOpen: () => void;
  readonly onFocus: () => void;
}

/** One bill or invoice in a list: who and which on the left, how much and when on the right. */
export function DocumentRow({ ref, title, detail, amount, status, voided, isOpen, onOpen, onFocus }: DocumentRowProps) {
  const struck = voided && "text-muted line-through";
  return (
    <button
      ref={ref}
      type="button"
      onClick={onOpen}
      onFocus={onFocus}
      className={cx(
        "grid w-full grid-cols-[1fr_auto] items-center gap-x-6 rounded-lg px-3 py-3 text-left transition -outline-offset-2 hover:bg-hover focus-visible:bg-hover active:bg-selected",
        isOpen && "bg-selected",
      )}
    >
      <span className="min-w-0">
        <span className={cx("block truncate font-medium", struck)}>{title}</span>
        <span className="mt-0.5 block truncate text-muted">{detail}</span>
      </span>
      <span className="text-right">
        <Money amount={amount} className={cx("block text-base font-medium", struck)} />
        <span className="mt-0.5 block">{status}</span>
      </span>
    </button>
  );
}
