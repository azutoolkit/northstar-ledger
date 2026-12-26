"use client";

import { type FormEvent, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import { Facts } from "@/features/shared/facts";
import { Group } from "@/features/shared/group";
import type { Vendor } from "@/ledger/books";
import { Button } from "@/ui/button";
import { useToasts } from "@/ui/toast";
import { ContactFields, useContact } from "./contact-fields";

const NONE = <span className="text-muted">None</span>;

/** How a vendor is reached, and how long their bills may take. */
export function VendorDetails({ vendor }: { readonly vendor: Vendor }) {
  const { mayChange } = useLedger();
  const [isChanging, setChanging] = useState(false);
  const { email, phone, address, termsDays } = vendor;
  return (
    <Group title="Details" aside={mayChange && !isChanging && <Button aria-label="Change details" onClick={() => setChanging(true)}>Change</Button>}>
      {isChanging ? (
        <ChangeForm vendor={vendor} onDone={() => setChanging(false)} />
      ) : (
        <div className="px-3">
          <Facts
            items={[
              ["Email", email ? <span className="wrap-anywhere">{email}</span> : NONE],
              ["Phone", phone ?? NONE],
              ["Address", address ? <span className="whitespace-pre-line wrap-anywhere">{address}</span> : NONE],
              ["Days to pay", termsDays === undefined ? <span className="text-muted">30, unless a bill says otherwise</span> : termsDays === 0 ? "Due at once" : String(termsDays)],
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
  const draft = useContact(vendor);
  const [problem, setProblem] = useState<string | null>(null);
  const save = (event: FormEvent) => {
    event.preventDefault();
    const result = run({ type: "change_vendor", vendorId: vendor.id, ...draft.contact });
    if (!result.ok) return setProblem(result.error.message);
    show({ text: `${vendor.name} is changed` });
    onDone();
  };
  return (
    <form onSubmit={save} noValidate className="max-w-lg space-y-4 px-3">
      <ContactFields draft={draft} takesFocus />
      <p className="text-pretty text-muted">A bill that names its own due date keeps it. The days to pay are for bills that do not.</p>
      <p role="alert" className="text-stop empty:hidden">{problem}</p>
      <div className="flex gap-2">
        <Button type="submit" variant="primary">Save</Button>
        <Button variant="ghost" onClick={onDone}>Cancel</Button>
      </div>
    </form>
  );
}
