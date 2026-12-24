"use client";

import { type FormEvent, useId, useState } from "react";
import { today } from "@/data/clock";
import { useSession } from "@/data/session";
import { useLedger } from "@/data/use-ledger";
import { addDays } from "@/ledger/calendar";
import type { Invoice } from "@/ledger/invoices";
import { ADDRESS, COLORS, type Color, INSTRUCTIONS, type Letterhead } from "@/ledger/letterhead";
import { cents } from "@/ledger/money";
import { paperOf } from "@/ledger/paper";
import { InvoicePaper } from "@/features/invoices/paper";
import { Group } from "@/features/shared/group";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { FileButton } from "@/ui/file-button";
import { useToasts } from "@/ui/toast";
import { shrinkPicture } from "./shrink-picture";

interface InvoiceLookProps {
  readonly letterhead: Letterhead;
  readonly salesTaxBps: number;
  readonly isOwner: boolean;
}

/** What customers see on every invoice, shown while it is changed. */
export function InvoiceLook({ letterhead, salesTaxBps, isOwner }: InvoiceLookProps) {
  const { company } = useSession();
  const { run } = useLedger();
  const { show } = useToasts();
  const [color, setColor] = useState<Color>(letterhead.color);
  const [address, setAddress] = useState(letterhead.address ?? "");
  const [instructions, setInstructions] = useState(letterhead.instructions ?? "");
  const [problem, setProblem] = useState<string | null>(null);
  const hasChanged = color !== letterhead.color || address !== (letterhead.address ?? "") || instructions !== (letterhead.instructions ?? "");

  const save = (event: FormEvent) => {
    event.preventDefault();
    const result = run({ type: "change_letterhead", changes: { color, address, instructions } });
    if (!result.ok) return setProblem(result.error.message);
    setProblem(null);
    show({ text: "Invoices are changed" });
  };
  const changeLogo = async (file: File | null) => {
    const logo = file ? await shrinkPicture(file) : "";
    if (logo === null) return setProblem("This is not a picture that can be used. Choose a PNG or JPEG file.");
    const result = run({ type: "change_logo", logo });
    setProblem(result.ok ? null : result.error.message);
  };

  const look: Letterhead = { ...letterhead, color, address: address.trim(), instructions: instructions.trim() };
  return (
    <Group title="Invoices">
      <div className="grid gap-8 px-3 lg:grid-cols-[minmax(0,20rem)_minmax(0,1fr)]">
        {isOwner ? (
          <form onSubmit={save} className="space-y-5">
            <div>
              <p className="mb-1.5 text-muted">Logo</p>
              <div className="flex flex-wrap items-center gap-2">
                <FileButton label="Logo" accept="image/png,image/jpeg,image/webp" onChoose={([file]) => file && void changeLogo(file)}>{letterhead.logo ? "Change logo" : "Add logo"}</FileButton>
                {letterhead.logo && <Button variant="ghost" onClick={() => void changeLogo(null)}>Remove</Button>}
              </div>
            </div>
            <Colors value={color} onChange={setColor} />
            <Field label="Your address">
              {({ className, ...control }) => <textarea {...control} rows={3} maxLength={ADDRESS.longest} value={address} onChange={(event) => setAddress(event.target.value)} className={`${className} field-text`} />}
            </Field>
            <Field label="How customers pay you">
              {({ className, ...control }) => (
                <textarea {...control} rows={3} maxLength={INSTRUCTIONS.longest} placeholder="Your bank, routing and account number" value={instructions} onChange={(event) => setInstructions(event.target.value)} className={`${className} field-text`} />
              )}
            </Field>
            <p role="alert" className="text-stop empty:hidden">{problem}</p>
            <Button type="submit" variant="primary" disabled={!hasChanged}>Save</Button>
          </form>
        ) : (
          <p className="text-pretty text-muted">This is how customers see your invoices. Only an owner can change it.</p>
        )}
        <div>
          <p className="mb-1.5 text-muted">An example</p>
          <InvoicePaper paper={paperOf({ letterhead: look, customers: [EXAMPLE_CUSTOMER] }, company, exampleOf(salesTaxBps))} logo={letterhead.logo} />
        </div>
      </div>
    </Group>
  );
}

const EXAMPLE_CUSTOMER = { id: "example", name: "Harbor Inn", termsDays: 14, address: "12 Quay Street\nAstoria, OR 97103" } as const;

const exampleOf = (taxBps: number): Invoice => ({
  id: "example",
  number: 1001,
  state: "ISSUED",
  customerId: EXAMPLE_CUSTOMER.id,
  issueDate: today(),
  dueDate: addDays(today(), EXAMPLE_CUSTOMER.termsDays),
  items: [
    { description: "First item", quantity: 12, unitPrice: cents(1850) },
    { description: "Second item", quantity: 1, unitPrice: cents(4500) },
  ],
  taxBps,
  preparedBy: "",
  payments: [],
  credits: [],
  revision: 0,
});

function Colors({ value, onChange }: { readonly value: Color; readonly onChange: (color: Color) => void }) {
  const name = useId();
  return (
    <fieldset>
      <legend className="mb-1.5 text-muted">Color</legend>
      <div className="flex flex-wrap">
        {(Object.keys(COLORS) as Color[]).map((color) => (
          <label key={color} title={COLORS[color]} className="relative grid size-8.5 cursor-pointer place-items-center rounded-full border-2 border-transparent transition has-checked:border-ink has-focus-visible:outline-2 has-focus-visible:outline-accent">
            <input type="radio" name={name} checked={color === value} onChange={() => onChange(color)} aria-label={COLORS[color]} className="sr-only" />
            <span aria-hidden style={{ backgroundColor: color }} className="size-6 rounded-full border border-line-strong" />
          </label>
        ))}
      </div>
    </fieldset>
  );
}
