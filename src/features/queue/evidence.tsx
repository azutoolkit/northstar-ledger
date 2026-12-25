import { Check, Minus } from "lucide-react";
import { type Proposal, isCredit } from "@/ledger/books";
import type { Assessment } from "@/ledger/policy";
import { Section } from "@/features/shared/facts";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { cx } from "@/ui/cx";

export function Evidence({ proposal, assessment }: { readonly proposal: Proposal; readonly assessment: Assessment }) {
  return (
    <>
      <Section title="What was checked" aside={assessment.stops.length === 0 && !isCredit(proposal) && <span className="text-muted tabular-nums">{assessment.confidence} of 100</span>}>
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
      <Section title={isCredit(proposal) ? "On the credit" : "On the bill"} aside={<Original document={proposal.document} />}>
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

/** The file itself opens in a tab of its own, where it can run nothing. */
function Original({ document: { name, fileId } }: { readonly document: Proposal["document"] }) {
  if (!fileId) return <span className="truncate pl-4 text-muted">{name}</span>;
  return (
    <a href={`/v1/documents/${encodeURIComponent(fileId)}/file`} target="_blank" rel="noreferrer" className={cx(linkStyle, "ml-4 truncate")}>
      {name}
      <span className="sr-only">, opens the original in a new tab</span>
    </a>
  );
}
