"use client";

import { type FormEvent, type ReactNode, useState } from "react";
import { type TaxNumberKind, taxNumbersOf } from "@/data/accounts";
import { useSession } from "@/data/session";
import { useLedger } from "@/data/use-ledger";
import { Trouble } from "@/features/account/parts";
import { useAsking } from "@/features/account/use-asking";
import { Facts } from "@/features/shared/facts";
import { Group } from "@/features/shared/group";
import type { Vendor } from "@/ledger/books";
import { type TaxForm, getsForm } from "@/ledger/vendors";
import { Button } from "@/ui/button";
import { Field, Segmented } from "@/ui/field";
import { useToasts } from "@/ui/toast";

type Choice = TaxForm | "UNDECIDED";

const CHOICES = [
  { value: "UNDECIDED", label: "Undecided" },
  { value: "NONE", label: "None" },
  { value: "SERVICES", label: "Services" },
  { value: "RENT", label: "Rent" },
] as const satisfies readonly { readonly value: Choice; readonly label: string }[];

const SHOWN: Readonly<Record<Choice, string>> = { UNDECIDED: "Not decided yet", NONE: "None", SERVICES: "1099-NEC, for services", RENT: "1099-MISC, for rent" };

const HINTS: Readonly<Record<Choice, string>> = {
  UNDECIDED: "While this is open, the 1099 report asks about them if they were paid for services or rent.",
  NONE: "For somebody who only sells goods, freight or storage, and for most corporations. Lawyers get one even when they are a corporation. Choose this for medical or health care too, and tell your accountant: they get another kind.",
  SERVICES: "For the work of somebody who is not your employee, with the parts that belong to it. Most corporations get none. Lawyers do.",
  RENT: "For rent paid to the owner of the place. Rent paid to a real estate agent or property manager gets none.",
};

const KINDS = [
  { value: "BUSINESS", label: "A business (EIN)" },
  { value: "PERSON", label: "A person (SSN, ITIN)" },
] as const satisfies readonly { readonly value: TaxNumberKind; readonly label: string }[];

/** Which 1099 a vendor gets, and what has to stand on it. */
export function VendorTax({ vendor }: { readonly vendor: Vendor }) {
  const { mayChange } = useLedger();
  const [isChanging, setChanging] = useState(false);
  return (
    <Group title="1099" aside={mayChange && !isChanging && <Button aria-label="Change the 1099" onClick={() => setChanging(true)}>Change</Button>}>
      {isChanging ? (
        <ChangeForm vendor={vendor} onDone={() => setChanging(false)} />
      ) : (
        <div className="px-3">
          <Facts
            items={[
              ["Form", vendor.taxForm ? SHOWN[vendor.taxForm] : <span className="text-muted">{SHOWN.UNDECIDED}</span>],
              ...(getsForm(vendor)
                ? [
                    ["Legal name", vendor.legalName ? <span className="wrap-anywhere">{vendor.legalName}</span> : <span className="text-muted">Missing</span>] as const,
                    ["Tax number", <TaxNumber key="number" vendor={vendor} />] as const,
                  ]
                : []),
            ]}
          />
        </div>
      )}
    </Group>
  );
}

function ChangeForm({ vendor, onDone }: { readonly vendor: Vendor; readonly onDone: () => void }) {
  const { run } = useLedger();
  const { show } = useToasts();
  const [choice, setChoice] = useState<Choice>(vendor.taxForm ?? "UNDECIDED");
  const [legalName, setLegalName] = useState(vendor.legalName ?? "");
  const [problem, setProblem] = useState<string | null>(null);
  const isForm = choice === "SERVICES" || choice === "RENT";
  const save = (event: FormEvent) => {
    event.preventDefault();
    const result = run({ type: "change_vendor_tax", vendorId: vendor.id, ...(choice === "UNDECIDED" ? {} : { form: choice }), ...(legalName.trim() ? { legalName } : {}) });
    if (!result.ok) return setProblem(result.error.message);
    show({ text: `The 1099 of ${vendor.name} is changed` });
    onDone();
  };
  return (
    <form onSubmit={save} noValidate className="max-w-lg space-y-4 px-3">
      <Segmented label="Which 1099 they get" value={choice} options={CHOICES} onChange={setChoice} />
      <p role="status" className="text-pretty text-muted">{HINTS[choice]}</p>
      {isForm && (
        <Field label="Legal name, as on their W-9">
          {(control) => <input {...control} autoComplete="off" maxLength={200} value={legalName} onChange={(event) => setLegalName(event.target.value)} />}
        </Field>
      )}
      {!isForm && vendor.taxNumberLast4 && <p className="text-pretty text-stop">Saving this deletes their tax number.</p>}
      <p role="alert" className="text-stop empty:hidden">{problem}</p>
      <div className="flex gap-2">
        <Button type="submit" variant="primary">Save</Button>
        <Button variant="ghost" onClick={onDone}>Cancel</Button>
      </div>
    </form>
  );
}

/** Goes to the server by itself and is never sent back, so what is shown are its last four digits. */
function TaxNumber({ vendor }: { readonly vendor: Vendor }) {
  const { client, actor } = useSession();
  const { mayChange, reload } = useLedger();
  const { show } = useToasts();
  const asking = useAsking();
  const [isEntering, setEntering] = useState(false);
  const mayEnter = mayChange && client.work !== undefined;
  const { taxNumberLast4, taxNumberKind } = vendor;

  const remove = async () => {
    if (!(await asking.ask(() => taxNumbersOf(actor.id).remove(vendor.id)))) return;
    show({ text: `The tax number of ${vendor.name} is deleted` });
    reload();
  };
  const entered = () => {
    setEntering(false);
    show({ text: `The tax number of ${vendor.name} is saved` });
    reload();
  };
  if (isEntering) return <NumberForm vendor={vendor} onCancel={() => setEntering(false)} onDone={entered} />;
  return (
    <div className="space-y-2.5">
      {taxNumberLast4 ? <p>Ends in <span className="figures">{taxNumberLast4}</span>{taxNumberKind && `, of ${taxNumberKind === "PERSON" ? "a person" : "a business"}`}</p> : <p className="text-muted">Missing</p>}
      {mayEnter && (
        <Buttons>
          <Button onClick={() => setEntering(true)}>{taxNumberLast4 ? "Change tax number" : "Enter tax number"}</Button>
          {taxNumberLast4 && <Button variant="ghost" disabled={asking.busy} onClick={() => void remove()}>Delete</Button>}
        </Buttons>
      )}
      <Trouble problem={asking.problem} />
    </div>
  );
}

const Buttons = ({ children }: { readonly children: ReactNode }) => <div className="flex flex-wrap gap-2">{children}</div>;

interface NumberFormProps {
  readonly vendor: Vendor;
  readonly onCancel: () => void;
  readonly onDone: () => void;
}

function NumberForm({ vendor, onCancel, onDone }: NumberFormProps) {
  const { actor } = useSession();
  const asking = useAsking();
  const [number, setNumber] = useState("");
  const [kind, setKind] = useState<TaxNumberKind>(vendor.taxNumberKind ?? "BUSINESS");
  const [isChecked, setChecked] = useState(false);
  const digits = number.replace(/[\s-]/g, "");
  const error = /^\d{9}$/.test(digits) ? undefined : "A tax number has 9 digits";
  const submit = async (event: FormEvent) => {
    event.preventDefault();
    setChecked(true);
    if (!error && (await asking.ask(() => taxNumbersOf(actor.id).enter(vendor.id, digits, kind)))) onDone();
  };
  return (
    <form noValidate onSubmit={(event) => void submit(event)} className="max-w-sm space-y-4">
      <Segmented label="Whose number" value={kind} options={KINDS} onChange={setKind} />
      <Field label="Tax number, from their W-9" error={isChecked ? error : undefined}>
        {({ className, ...control }) => (
          <input {...control} autoFocus inputMode="numeric" autoComplete="off" spellCheck={false} maxLength={14} value={number} onChange={(event) => setNumber(event.target.value)} className={`${className} figures`} />
        )}
      </Field>
      <p className="text-pretty text-muted">It is stored encrypted. Afterwards only the last four digits are shown.</p>
      <Trouble problem={asking.problem} />
      <Buttons>
        <Button type="submit" variant="primary" disabled={asking.busy}>Save tax number</Button>
        <Button variant="ghost" onClick={onCancel}>Cancel</Button>
      </Buttons>
    </form>
  );
}
