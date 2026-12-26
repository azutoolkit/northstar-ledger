"use client";

import { ChevronLeft, ChevronRight } from "lucide-react";
import { useRouter } from "next/navigation";
import { type FormEvent, useState } from "react";
import { today } from "@/data/clock";
import { isIsoDate } from "@/ledger/calendar";
import { type Span, type SpanKind, neighbour, spanAround, spanKey, spanName } from "@/ledger/spans";
import { Button, IconButton } from "@/ui/button";
import { Field, Segmented } from "@/ui/field";

const KINDS = [
  { value: "month", label: "Month" },
  { value: "quarter", label: "Quarter" },
  { value: "year", label: "Year" },
  { value: "days", label: "Dates" },
] as const satisfies readonly { readonly value: SpanKind; readonly label: string }[];

interface SpanPickerProps {
  readonly span: Span;
  /** The page whose address says which days it is about. */
  readonly page: string;
}

export function SpanPicker({ span, page }: SpanPickerProps) {
  const router = useRouter();
  const [isTyping, setIsTyping] = useState(false);
  const go = (next: Span) => router.replace(`${page}?period=${spanKey(next)}`, { scroll: false });
  const kind = isTyping ? "days" : span.kind;
  const choose = (next: SpanKind) => {
    setIsTyping(next === "days");
    // Today when it is in there, so "Month" after this year is this month and not January.
    if (next !== "days") go(spanAround(next, span.from <= today() && today() <= span.to ? today() : span.to));
  };
  return (
    <div className="space-y-4 px-3 print:hidden">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <Segmented label="How long" value={kind} options={KINDS} onChange={choose} />
        {kind !== "days" && (
          <div className="flex items-center">
            <IconButton label={`Back to ${spanName(neighbour(span))}`} onClick={() => go(neighbour(span))}>
              <ChevronLeft className="size-4" />
            </IconButton>
            <IconButton label={`On to ${spanName(neighbour(span, -1))}`} disabled={span.to >= today()} className="disabled:pointer-events-none disabled:opacity-35" onClick={() => go(neighbour(span, -1))}>
              <ChevronRight className="size-4" />
            </IconButton>
          </div>
        )}
      </div>
      {kind === "days" && <Dates span={span} onChoose={go} />}
    </div>
  );
}

function Dates({ span, onChoose }: { readonly span: Span; readonly onChoose: (span: Span) => void }) {
  const [from, setFrom] = useState<string>(span.from);
  const [to, setTo] = useState<string>(span.to < today() ? span.to : today());
  const isBackwards = from > to;
  const submit = (event: FormEvent) => {
    event.preventDefault();
    if (isIsoDate(from) && isIsoDate(to) && !isBackwards) onChoose({ kind: "days", from, to });
  };
  return (
    <form onSubmit={submit} className="flex flex-wrap items-start gap-3">
      <Field label="From">{({ className, ...control }) => <input {...control} type="date" required min="2000-01-01" value={from} onChange={(event) => setFrom(event.target.value)} className={`${className} max-w-40`} />}</Field>
      <Field label="To" error={isBackwards ? "This is before the first day." : undefined}>
        {({ className, ...control }) => <input {...control} type="date" required min="2000-01-01" value={to} onChange={(event) => setTo(event.target.value)} className={`${className} max-w-40`} />}
      </Field>
      <Button type="submit" className="mt-6.5" disabled={isBackwards}>Show</Button>
    </form>
  );
}
