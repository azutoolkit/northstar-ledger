"use client";

import { type FormEvent, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import type { Books, Vendor } from "@/ledger/books";
import { differInForm } from "@/ledger/names";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { DrawerLayout } from "@/ui/sheet";
import { ContactFields, useContact } from "./contact-fields";

/** Somebody the company buys from, before their first bill. */
export function NewVendor({ books, onAdded }: { readonly books: Books; readonly onAdded: (vendor: Vendor) => void }) {
  const { run } = useLedger();
  const [name, setName] = useState("");
  const contact = useContact();
  const [problem, setProblem] = useState<string | null>(null);
  const near = books.vendors.find((vendor) => differInForm(vendor.name, name));

  const submit = (event: FormEvent) => {
    event.preventDefault();
    const result = run({ type: "add_vendor", vendor: { id: `v-${crypto.randomUUID()}`, name, ...contact.contact } });
    if (!result.ok) return setProblem(result.error.message);
    if (result.value.kind === "vendor_added") onAdded(result.value.vendor);
  };
  return (
    <DrawerLayout title="Add a vendor" subtitle="Somebody you buy from">
      <form noValidate onSubmit={submit} className="mt-2 space-y-4">
        <Field label="Name, as on their bills">
          {(control) => <input {...control} autoFocus autoComplete="off" maxLength={200} value={name} onChange={(event) => setName(event.target.value)} />}
        </Field>
        <p role="status" className="text-pretty empty:hidden">{near && `You also have ${near.name}. Add this one only if it is another company.`}</p>
        <ContactFields draft={contact} />
        <p className="text-pretty text-muted">The name cannot be changed later, because uploaded bills are recognized by it.</p>
        <p role="alert" className="text-pretty text-stop empty:hidden">{problem}</p>
        <div className="flex justify-end"><Button type="submit" variant="primary">Add vendor</Button></div>
      </form>
    </DrawerLayout>
  );
}
