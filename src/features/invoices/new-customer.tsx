"use client";

import { type KeyboardEvent, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import type { Customer } from "@/ledger/invoices";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";

interface NewCustomerProps {
  readonly onAdded: (customer: Customer) => void;
  readonly onCancel: () => void;
}

/** Sits inside the invoice's own form, so Enter adds the customer and does not save the invoice. */
export function NewCustomer({ onAdded, onCancel }: NewCustomerProps) {
  const { run } = useLedger();
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [days, setDays] = useState("30");
  const [problem, setProblem] = useState<string | null>(null);

  const add = () => {
    const termsDays = /^\d{1,3}$/.test(days.trim()) ? Number(days) : Number.NaN;
    const result = run({ type: "add_customer", customer: { id: crypto.randomUUID(), name, termsDays, ...(email.trim() ? { email } : {}) } });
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
            {(control) => <input {...control} autoComplete="off" maxLength={200} autoFocus value={name} onChange={(event) => setName(event.target.value)} />}
          </Field>
        </div>
        <Field label="Email, for reminders">
          {(control) => <input {...control} type="email" autoComplete="off" maxLength={254} value={email} onChange={(event) => setEmail(event.target.value)} />}
        </Field>
        <Field label="Days to pay">
          {({ className, ...control }) => (
            <input {...control} inputMode="numeric" autoComplete="off" value={days} onChange={(event) => setDays(event.target.value)} className={`${className} figures text-right`} />
          )}
        </Field>
      </div>
      <p role="alert" className="mt-3 text-stop empty:hidden">{problem}</p>
      <div className="mt-4 flex justify-end gap-2">
        <Button variant="ghost" onClick={onCancel}>Cancel</Button>
        <Button onClick={add}>Add customer</Button>
      </div>
    </fieldset>
  );
}
