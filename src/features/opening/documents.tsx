"use client";

import { Plus, X } from "lucide-react";
import { memo, useCallback, useId, useState } from "react";
import { Money } from "@/features/shared/money";
import { ZERO, parseMoney, sumBy } from "@/ledger/money";
import { Button, IconButton } from "@/ui/button";
import { cx } from "@/ui/cx";
import { FileButton } from "@/ui/file-button";
import { useToasts } from "@/ui/toast";
import { type DocumentErrors, type DocumentKind, type Typed, type TypedDocument, blankDocument, documentFrom } from "./draft";
import { useOpeningCommands } from "./use-opening-commands";

const MAX_BYTES = 1024 * 1024;

type FieldName = keyof DocumentErrors;

const FIELDS = {
  invoices: [["party", "Customer"], ["email", "Email"], ["number", "Number"], ["issued", "Date"], ["dueDate", "Due"], ["due", "Still owed"]],
  bills: [["party", "Vendor"], ["number", "Number"], ["issued", "Date"], ["dueDate", "Due"], ["due", "Still owed"]],
} as const satisfies Record<DocumentKind, readonly (readonly [FieldName, string])[]>;

const COLUMNS: Readonly<Record<DocumentKind, string>> = {
  invoices: "lg:grid-cols-[1.2fr_1.2fr_5.5rem_8.75rem_8.75rem_7rem_2.25rem]",
  bills: "lg:grid-cols-[1fr_7rem_8.75rem_8.75rem_7rem_2.25rem]",
};

const INPUT: Readonly<Record<FieldName, { readonly type?: string; readonly inputMode?: "decimal"; readonly maxLength?: number }>> = {
  party: { maxLength: 200 }, email: { type: "email", maxLength: 254 }, number: { maxLength: 64 }, issued: { type: "date" }, dueDate: { type: "date" }, due: { inputMode: "decimal" },
};

interface DocumentsProps {
  readonly kind: DocumentKind;
  readonly documents: readonly TypedDocument[];
  /** Missing until somebody tried to post. */
  readonly errors: ReadonlyMap<string, DocumentErrors> | undefined;
  readonly onChange: (next: (before: Typed) => Typed) => void;
}

/** Old invoices or bills, typed or read from a list the old books export. */
export function Documents({ kind, documents, errors, onChange }: DocumentsProps) {
  const { busy, readList } = useOpeningCommands();
  const { show } = useToasts();
  const [isReading, setIsReading] = useState(false);
  const noun = kind === "invoices" ? "invoice" : "bill";

  const edit = useCallback(
    (next: (before: readonly TypedDocument[]) => readonly TypedDocument[]) => onChange((before) => ({ ...before, [kind]: next(before[kind]) })),
    [kind, onChange],
  );
  const set = useCallback(
    (key: string, field: FieldName, value: string) => edit((before) => before.map((document) => (document.key === key ? { ...document, [field]: value } : document))),
    [edit],
  );
  const remove = useCallback((key: string) => edit((before) => before.filter((document) => document.key !== key)), [edit]);

  const readFile = async (file: File) => {
    if (file.size > MAX_BYTES) return show({ text: "This file is larger than 1 MB.", tone: "problem" });
    setIsReading(true);
    const content = await file.text().catch(() => null);
    const listed = content === null ? null : await readList(content);
    setIsReading(false);
    if (content === null) show({ text: `${file.name} could not be read from this device.`, tone: "problem" });
    if (!listed) return;
    edit((before) => [...before, ...listed.map(documentFrom)]);
    show({ text: `${listed.length} ${listed.length === 1 ? noun : `${noun}s`} read. Check them before you post.` });
  };

  return (
    <>
      {documents.length > 0 && (
        <>
          <div aria-hidden className={cx("mb-1.5 hidden gap-x-2 text-muted lg:grid", COLUMNS[kind])}>
            {FIELDS[kind].map(([field, label]) => <span key={field}>{label}</span>)}
          </div>
          <ol className="space-y-6 lg:space-y-2">
            {documents.map((document, index) => (
              <Row key={document.key} kind={kind} document={document} place={index + 1} errors={errors?.get(document.key)} onSet={set} onRemove={remove} />
            ))}
          </ol>
          <p className="mt-4 flex justify-between gap-4 border-t pt-3 font-medium lg:pr-11">
            {documents.length} {documents.length === 1 ? noun : `${noun}s`}
            <Money amount={sumBy(documents, ({ due }) => parseMoney(due) ?? ZERO)} />
          </p>
        </>
      )}
      <div className={cx("flex flex-wrap gap-2", documents.length > 0 && "mt-4")}>
        <Button onClick={() => edit((before) => [...before, blankDocument()])}>
          <Plus aria-hidden className="size-4" />
          Add {kind === "invoices" ? "an invoice" : "a bill"}
        </Button>
        <FileButton label={`List of ${kind}`} accept=".csv,text/csv" disabled={busy || isReading} onChoose={([file]) => file && void readFile(file)}>
          Read a CSV file
        </FileButton>
      </div>
    </>
  );
}

interface RowProps {
  readonly kind: DocumentKind;
  readonly document: TypedDocument;
  readonly place: number;
  readonly errors: DocumentErrors | undefined;
  readonly onSet: (key: string, field: FieldName, value: string) => void;
  readonly onRemove: (key: string) => void;
}

/** A line of a table where there is room, a small form where there is not. A list may have a thousand of them. */
const Row = memo(function Row({ kind, document, place, errors, onSet, onRemove }: RowProps) {
  const id = useId();
  return (
    <li className="relative">
      <fieldset className={cx("grid grid-cols-2 items-start gap-x-2 gap-y-3", COLUMNS[kind])}>
        <legend className="sr-only">{kind === "invoices" ? "Invoice" : "Bill"} {place}</legend>
        {FIELDS[kind].map(([field, label]) => {
          const error = errors?.[field];
          return (
            <div key={field} className={cx("min-w-0", (field === "party" || field === "email") && "col-span-2 lg:col-span-1")}>
              <label htmlFor={`${id}-${field}`} className="mb-1.5 block text-muted lg:sr-only">{label}</label>
              <input
                id={`${id}-${field}`}
                {...INPUT[field]}
                autoComplete="off"
                aria-invalid={error !== undefined}
                aria-describedby={error ? `${id}-${field}-error` : undefined}
                className={cx(
                  "h-9 w-full rounded-lg border border-line-strong bg-canvas px-2.5 transition hover:border-muted aria-invalid:border-stop",
                  field === "due" && "figures lg:text-right",
                )}
                value={document[field]}
                onChange={(event) => onSet(document.key, field, event.target.value)}
              />
              {error && <p id={`${id}-${field}-error`} className="mt-1 text-stop">{error}</p>}
            </div>
          );
        })}
        <IconButton label={`Remove ${kind === "invoices" ? "invoice" : "bill"} ${place}`} className="absolute -top-2.5 -right-2 lg:static" onClick={() => onRemove(document.key)}>
          <X className="size-4" />
        </IconButton>
      </fieldset>
    </li>
  );
});
