"use client";

import { type KeyboardEvent, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import type { Customer } from "@/ledger/invoices";
import { ADDRESS } from "@/ledger/letterhead";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";

interface NewCustomerProps {
  /** What is filled in already. Nothing is added before somebody says so. */
  readonly from?: { readonly name: string; readonly email?: string; readonly address?: string } | undefined;
  /** False where the form is there before anybody asked for it. */
  readonly takesFocus?: boolean;
  readonly onAdded: (customer: Customer) => void;
  readonly onCancel: () => void;
}

/** Sits inside another form, so Enter adds the customer and does nothing else. */
export function NewCustomer({ from, takesFocus = true, onAdded, onCancel }: NewCustomerProps) {
  const { run } = useLedger();
  const [name, setName] = useState(from?.name ?? "");
  const [email, setEmail] = useState(from?.email ?? "");
  const [address, setAddress] = useState(from?.address ?? "");
  const [days, setDays] = useState("30");
  const [problem, setProblem] = useState<string | null>(null);

  const add = () => {
    const termsDays = /^\d{1,3}$/.test(days.trim()) ? Number(days) : Number.NaN;
    const result = run({ type: "add_customer", customer: { id: crypto.randomUUID(), name, termsDays, ...(email.trim() ? { email } : {}), ...(address.trim() ? { address } : {}) } });
    if (!result.ok) return setProblem(result.error.message);
    if (result.value.kind === "customer_added") onAdded(result.value.customer);
  };
  const onKeyDown = (event: KeyboardEvent) => {
    if (event.key !== "Enter" || !(event.target instanceof HTMLInputElement)) return;
    event.preventDefault();
    add();
  };

  return (
    <fieldset className="mt-3 rounded-xl border p-4" onKeyDown={onKeyDown}>
      <legend className="px-1 font-medium">New customer</legend>
      <div className="grid grid-cols-[1fr_7rem] gap-x-3 gap-y-4">
        <div className="col-span-2">
          <Field label="Name">
            {(control) => <input {...control} autoComplete="off" maxLength={200} autoFocus={takesFocus} value={name} onChange={(event) => setName(event.target.value)} />}
          </Field>
        </div>
        <Field label="Email, for invoices">
          {(control) => <input {...control} type="email" autoComplete="off" maxLength={254} value={email} onChange={(event) => setEmail(event.target.value)} />}
        </Field>
        <Field label="Days to pay">
          {({ className, ...control }) => (
            <input {...control} inputMode="numeric" autoComplete="off" value={days} onChange={(event) => setDays(event.target.value)} className={`${className} figures text-right`} />
          )}
        </Field>
        <div className="col-span-2">
          <Field label="Address">
            {({ className, ...control }) => <textarea {...control} rows={2} maxLength={ADDRESS.longest} value={address} onChange={(event) => setAddress(event.target.value)} className={`${className} field-text`} />}
          </Field>
        </div>
      </div>
      <p role="alert" className="mt-3 text-stop empty:hidden">{problem}</p>
      <div className="mt-4 flex justify-end gap-2">
        <Button variant="ghost" onClick={onCancel}>Cancel</Button>
        <Button onClick={add}>Add customer</Button>
      </div>
    </fieldset>
  );
}
