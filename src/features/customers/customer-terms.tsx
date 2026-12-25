"use client";

import { type FormEvent, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import type { Customer } from "@/ledger/invoices";
import { ADDRESS } from "@/ledger/letterhead";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { useToasts } from "@/ui/toast";

const daysText = (days: number): string => (days === 0 ? "Due at once" : `${days} ${days === 1 ? "day" : "days"} to pay`);

export const termsText = ({ termsDays, email }: Customer): string => `${daysText(termsDays)}, ${email ?? "no email"}`;

/** What a customer has agreed to, and where their invoices go. */
export function CustomerTerms({ customer, onDone }: { readonly customer: Customer; readonly onDone: () => void }) {
  const { run } = useLedger();
  const { show } = useToasts();
  const [email, setEmail] = useState(customer.email ?? "");
  const [address, setAddress] = useState(customer.address ?? "");
  const [days, setDays] = useState(String(customer.termsDays));
  const [problem, setProblem] = useState<string | null>(null);
  const save = (event: FormEvent) => {
    event.preventDefault();
    const termsDays = /^\d{1,3}$/.test(days.trim()) ? Number(days) : Number.NaN;
    const result = run({ type: "change_customer", customerId: customer.id, termsDays, ...(email.trim() ? { email } : {}), ...(address.trim() ? { address } : {}) });
    if (!result.ok) return setProblem(result.error.message);
    show({ text: `${customer.name} is changed` });
    onDone();
  };
  return (
    // The rules word what is wrong with an address, so the browser does not.
    <form onSubmit={save} noValidate className="max-w-lg space-y-4 px-3">
      <div className="grid grid-cols-[1fr_7rem] gap-x-3">
        <Field label="Email, for invoices and reminders">
          {(control) => <input {...control} type="email" autoComplete="off" maxLength={254} autoFocus value={email} onChange={(event) => setEmail(event.target.value)} />}
        </Field>
        <Field label="Days to pay">
          {({ className, ...control }) => (
            <input {...control} inputMode="numeric" autoComplete="off" value={days} onChange={(event) => setDays(event.target.value)} className={`${className} figures text-right`} />
          )}
        </Field>
      </div>
      <Field label="Address, for invoices">
        {({ className, ...control }) => <textarea {...control} rows={3} maxLength={ADDRESS.longest} value={address} onChange={(event) => setAddress(event.target.value)} className={`${className} field-text`} />}
      </Field>
      <p className="text-pretty text-muted">New invoices use the days to pay. Those already written keep their due date.</p>
      <p role="alert" className="text-stop empty:hidden">{problem}</p>
      <div className="flex gap-2">
        <Button type="submit" variant="primary">Save</Button>
        <Button variant="ghost" onClick={onDone}>Cancel</Button>
      </div>
    </form>
  );
}
