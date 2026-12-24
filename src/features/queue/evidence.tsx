import { Check, Minus } from "lucide-react";
import type { Proposal } from "@/ledger/books";
import type { Assessment } from "@/ledger/policy";
import { Section } from "@/features/shared/facts";
import { Money } from "@/features/shared/money";
import { cx } from "@/ui/cx";

export function Evidence({ proposal, assessment }: { readonly proposal: Proposal; readonly assessment: Assessment }) {
  return (
    <>
      <Section title="What was checked" aside={assessment.stops.length === 0 && <span className="text-muted tabular-nums">{assessment.confidence} of 100</span>}>
        <ul className="space-y-2.5">
          {assessment.signals.map((signal) => (
            <li key={signal.id} className="flex items-start gap-3">
              {signal.passed ? (
                <Check aria-label="Yes" className="mt-0.5 size-4 shrink-0 text-accent" />
              ) : (
                <Minus aria-label="No" className="mt-0.5 size-4 shrink-0 text-muted" />
              )}
              <span className={cx("flex-1 whitespace-nowrap", !signal.passed && "text-muted")}>{signal.label}</span>
              <span className="text-right text-muted">{signal.detail}</span>
            </li>
          ))}
        </ul>
      </Section>
      <Section title="On the bill" aside={<span className="truncate pl-4 text-muted">{proposal.document.name}</span>}>
        <ul className="space-y-2.5">
          {proposal.document.lines.map((line) => (
            <li key={line.description} className="flex justify-between gap-4">
              <span>{line.description}</span>
              <Money amount={line.amount} />
            </li>
          ))}
        </ul>
      </Section>
    </>
  );
}
