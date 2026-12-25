"use client";

import { ArrowRight, FileText, Upload } from "lucide-react";
import type { SalesDocument } from "@/data/use-sales-documents";
import { plural } from "@/features/shared/format";
import { IncomingFiles } from "@/features/shared/incoming-files";
import { READABLE } from "@/features/shared/use-sending-files";
import { cx } from "@/ui/cx";
import { FileButton } from "@/ui/file-button";
import type { IncomingContractsState } from "./use-incoming-contracts";

export function UploadContract({ onAdd }: { readonly onAdd: (files: Iterable<File>) => void }) {
  return (
    <FileButton label="Contracts to upload" accept={READABLE} multiple icon={<Upload aria-hidden className="size-4" />} onChoose={onAdd}>
      Upload a contract
    </FileButton>
  );
}

const waiting = ({ listed, billed }: SalesDocument): string =>
  billed.length === 0 ? `Ready to check, ${plural(listed, "payment", "payments")}` : `${listed - billed.length} of ${plural(listed, "payment", "payments")} not billed yet`;

interface IncomingContractsProps {
  readonly incoming: IncomingContractsState;
  readonly openId: string | null;
  readonly register: (id: string) => (element: HTMLElement | null) => void;
  readonly onFocus: (id: string) => void;
  readonly onOpen: (id: string) => void;
}

/** Contracts and invoices on their way to becoming drafts. */
export function IncomingContracts({ incoming: { sending, files, decide }, openId, register, onFocus, onOpen }: IncomingContractsProps) {
  return (
    <IncomingFiles
      sending={sending}
      files={files}
      onDecide={decide && ((file, what) => void decide(file, what))}
      ready={(file) => (
        <button
          ref={register(file.id)}
          type="button"
          onClick={() => onOpen(file.id)}
          onFocus={() => onFocus(file.id)}
          className={cx(
            "flex min-h-16 w-full items-center gap-4 rounded-lg px-3 py-3 text-left transition -outline-offset-2 hover:bg-hover focus-visible:bg-hover active:bg-selected",
            openId === file.id && "bg-selected",
          )}
        >
          <FileText aria-hidden className="size-4 shrink-0 text-accent" />
          <span className="min-w-0 flex-1">
            <span className="block truncate font-medium">{file.name}</span>
            <span className="mt-0.5 block text-muted">{waiting(file)}</span>
          </span>
          <ArrowRight aria-hidden className="size-4 shrink-0 text-muted" />
        </button>
      )}
    />
  );
}
