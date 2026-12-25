"use client";

import type { IncomingDocument } from "@/ledger/books";
import { IncomingFiles } from "@/features/shared/incoming-files";
import { READABLE } from "@/features/shared/use-sending-files";
import { FileButton } from "@/ui/file-button";

export function AddBill({ onAdd }: { readonly onAdd: (files: Iterable<File>) => void }) {
  return (
    <FileButton label="Bills to add" accept={READABLE} multiple onChoose={onAdd}>
      Add a bill
    </FileButton>
  );
}

interface IncomingBillsProps {
  readonly sending: readonly string[];
  readonly documents: readonly IncomingDocument[];
  readonly onDecide: (document: IncomingDocument, what: "retry" | "dismiss") => void;
}

/** Bills on their way into the queue. */
export function IncomingBills({ sending, documents, onDecide }: IncomingBillsProps) {
  return <IncomingFiles sending={sending} files={documents} onDecide={onDecide} />;
}
