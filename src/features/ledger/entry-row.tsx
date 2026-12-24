"use client";

import { ChevronRight } from "lucide-react";
import { AnimatePresence, motion } from "motion/react";
import type { Ref } from "react";
import { type JournalEntry, totalDebit } from "@/ledger/journal";
import type { Cents } from "@/ledger/money";
import { shortDate } from "@/features/shared/format";
import { JournalPreview } from "@/features/shared/journal-preview";
import { Money } from "@/features/shared/money";
import { Button } from "@/ui/button";
import { cx } from "@/ui/cx";
import { SETTLE } from "@/ui/motion";

interface EntryRowProps {
  readonly ref: Ref<HTMLButtonElement>;
  readonly entry: JournalEntry;
  /** What the entry did to the filtered account, when there is one. */
  readonly effect: Cents | null;
  readonly isReversed: boolean;
  readonly isExpanded: boolean;
  readonly onToggle: () => void;
  readonly onOpen: () => void;
  readonly onFocus: () => void;
}

export function EntryRow({ ref, entry, effect, isReversed, isExpanded, onToggle, onOpen, onFocus }: EntryRowProps) {
  const panelId = `lines-${entry.id}`;
  return (
    <li className="border-b last:border-b-0">
      <button
        ref={ref}
        type="button"
        aria-expanded={isExpanded}
        aria-controls={panelId}
        onClick={onToggle}
        onFocus={onFocus}
        className="grid w-full grid-cols-[1rem_1fr_auto] items-center gap-x-3 rounded-lg px-3 py-2.5 text-left transition -outline-offset-2 hover:bg-hover focus-visible:bg-hover sm:grid-cols-[1rem_3.25rem_2.25rem_1fr_auto]"
      >
        <ChevronRight aria-hidden className={cx("size-4 text-muted transition duration-200", isExpanded && "rotate-90")} />
        <time dateTime={entry.postingDate} className="hidden text-muted sm:block">{shortDate(entry.postingDate)}</time>
        <span className="figures hidden text-right text-muted sm:block">{entry.number}</span>
        <span className="min-w-0">
          <span className={cx("block truncate", isReversed && "text-muted line-through")}>{entry.description}</span>
          <span className="block text-muted sm:hidden">{shortDate(entry.postingDate)}</span>
        </span>
        <Money amount={effect ?? totalDebit(entry.lines)} />
      </button>
      <AnimatePresence initial={false}>
        {isExpanded && (
          <motion.div id={panelId} className="overflow-hidden" initial={{ height: 0, opacity: 0 }} animate={{ height: "auto", opacity: 1 }} exit={{ height: 0, opacity: 0 }} transition={SETTLE}>
            <div className="px-3 pt-2 pb-5 sm:pl-10">
              <JournalPreview caption={`Lines of entry ${entry.number}`} lines={entry.lines} />
              <Button variant="ghost" onClick={onOpen} className="mt-2 -ml-3">
                Open entry
              </Button>
            </div>
          </motion.div>
        )}
      </AnimatePresence>
    </li>
  );
}
