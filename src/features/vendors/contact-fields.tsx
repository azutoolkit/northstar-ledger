"use client";

import { useState } from "react";
import type { Vendor } from "@/ledger/books";
import { ADDRESS } from "@/ledger/letterhead";
import type { VendorContact } from "@/ledger/vendors";
import { Field } from "@/ui/field";

/** What is typed, which may not make sense yet. The rules word what is wrong with it. */
export function useContact(vendor?: Vendor) {
  const [typed, setTyped] = useState(() => ({ email: vendor?.email ?? "", phone: vendor?.phone ?? "", address: vendor?.address ?? "", days: String(vendor?.termsDays ?? "") }));
  const days = typed.days.trim();
  const contact: VendorContact = {
    ...(days ? { termsDays: /^\d{1,3}$/.test(days) ? Number(days) : Number.NaN } : {}),
    ...(typed.email.trim() ? { email: typed.email } : {}),
    ...(typed.phone.trim() ? { phone: typed.phone } : {}),
    ...(typed.address.trim() ? { address: typed.address } : {}),
  };
  return { typed, contact, set: (change: Partial<typeof typed>) => setTyped((before) => ({ ...before, ...change })) };
}

interface ContactFieldsProps {
  readonly draft: ReturnType<typeof useContact>;
  readonly takesFocus?: boolean;
}

export function ContactFields({ draft: { typed, set }, takesFocus = false }: ContactFieldsProps) {
  return (
    <>
      <Field label="Email">
        {(control) => <input {...control} type="email" autoComplete="off" maxLength={254} autoFocus={takesFocus} value={typed.email} onChange={(event) => set({ email: event.target.value })} />}
      </Field>
      <div className="grid grid-cols-[1fr_7rem] gap-x-3">
        <Field label="Phone">
          {(control) => <input {...control} type="tel" autoComplete="off" maxLength={40} value={typed.phone} onChange={(event) => set({ phone: event.target.value })} />}
        </Field>
        <Field label="Days to pay">
          {({ className, ...control }) => (
            <input {...control} inputMode="numeric" autoComplete="off" placeholder="30" value={typed.days} onChange={(event) => set({ days: event.target.value })} className={`${className} figures text-right`} />
          )}
        </Field>
      </div>
      <Field label="Address">
        {({ className, ...control }) => <textarea {...control} rows={3} maxLength={ADDRESS.longest} value={typed.address} onChange={(event) => set({ address: event.target.value })} className={`${className} field-text`} />}
      </Field>
    </>
  );
}
