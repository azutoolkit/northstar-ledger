"use client";

import { CircleAlert, LoaderCircle, Plus } from "lucide-react";
import { AnimatePresence } from "motion/react";
import { type ReactNode, useRef } from "react";
import type { IncomingDocument } from "@/ledger/books";
import { CollapsingRow } from "@/features/shared/collapsing-row";
import { Button } from "@/ui/button";

export function AddBill({ onAdd }: { readonly onAdd: (files: Iterable<File>) => void }) {
  const input = useRef<HTMLInputElement>(null);
  return (
    <>
      <input
        ref={input}
        type="file"
        multiple
        hidden
        aria-label="Bills to add"
        accept="application/pdf,image/png,image/jpeg"
        onChange={(event) => {
          onAdd(Array.from(event.target.files ?? []));
          // The same file can be chosen again.
          event.target.value = "";
        }}
      />
      <Button onClick={() => input.current?.click()}>
        <Plus aria-hidden className="size-4" />
        Add a bill
      </Button>
    </>
  );
}

interface IncomingBillsProps {
  readonly sending: readonly string[];
  readonly documents: readonly IncomingDocument[];
  readonly onDecide: (document: IncomingDocument, what: "retry" | "dismiss") => void;
}

/** Bills on their way into the queue. */
export function IncomingBills({ sending, documents, onDecide }: IncomingBillsProps) {
  return (
    <section aria-label="Coming in" aria-live="polite" className="mb-9 empty:hidden">
      <ul className="border-y empty:hidden">
        <AnimatePresence initial={false}>
          {sending.map((name, index) => (
            <CollapsingRow key={`${name}-${index}`}>
              <Row icon={<Busy />} name={name} detail="Sending" />
            </CollapsingRow>
          ))}
          {documents.map((document) => (
            <CollapsingRow key={document.id}>
              {document.status === "FAILED" ? (
                <Row icon={<CircleAlert aria-hidden className="size-4 text-stop" />} name={document.name} detail={document.problem ?? "This file could not be read."}>
                  <Button variant="ghost" onClick={() => onDecide(document, "dismiss")}>
                    Dismiss
                  </Button>
                  <Button onClick={() => onDecide(document, "retry")}>Try again</Button>
                </Row>
              ) : (
                <Row icon={<Busy />} name={document.name} detail="Being read" />
              )}
            </CollapsingRow>
          ))}
        </AnimatePresence>
      </ul>
    </section>
  );
}

const Busy = () => <LoaderCircle aria-hidden className="size-4 animate-spin text-muted motion-reduce:animate-none" />;

interface RowProps {
  readonly icon: ReactNode;
  readonly name: string;
  readonly detail: string;
  readonly children?: ReactNode;
}

function Row({ icon, name, detail, children }: RowProps) {
  return (
    <div className="flex min-h-16 flex-wrap items-center gap-x-4 gap-y-2 px-3 py-3">
      <span className="shrink-0">{icon}</span>
      <span className="min-w-0 flex-1 basis-40">
        <span className="block truncate font-medium">{name}</span>
        <span className="mt-0.5 block text-pretty text-muted">{detail}</span>
      </span>
      {children && <span className="flex gap-2">{children}</span>}
    </div>
  );
}
