"use client";

import { type FormEvent, useMemo, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import type { Customer } from "@/ledger/invoices";
import { ADDRESS } from "@/ledger/letterhead";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { useToasts } from "@/ui/toast";
import { Group } from "@/features/shared/group";

const PAGE = 20;

export function Customers({ customers }: { readonly customers: readonly Customer[] }) {
  const [wanted, setWanted] = useState("");
  const [shown, setShown] = useState(PAGE);
  const found = useMemo(() => {
    const text = wanted.trim().toLowerCase();
    return customers.filter(({ name, email }) => name.toLowerCase().includes(text) || email?.includes(text)).toSorted((a, b) => a.name.localeCompare(b.name));
  }, [customers, wanted]);
  return (
    <Group title="Customers">
      {customers.length > PAGE && (
        <div className="mb-2 max-w-sm px-3">
          <Field label="Find a customer">
            {(control) => (
              <input
                {...control} type="search" autoComplete="off" value={wanted}
                onChange={(event) => {
                  setWanted(event.target.value);
                  setShown(PAGE);
                }}
              />
            )}
          </Field>
        </div>
      )}
      {found.length === 0 && (
        <p className="px-3 text-pretty text-muted">{customers.length === 0 ? "You add a customer while writing their first invoice." : "No customer has this in their name or email."}</p>
      )}
      <ul>
        {found.slice(0, shown).map((customer) => (
          <Row key={customer.id} customer={customer} />
        ))}
      </ul>
      {found.length > shown && (
        <div className="py-3 text-center">
          <Button variant="ghost" onClick={() => setShown(shown + PAGE)}>Show more</Button>
        </div>
      )}
    </Group>
  );
}

const termsText = (days: number): string => (days === 0 ? "Due at once" : `${days} ${days === 1 ? "day" : "days"} to pay`);

function Row({ customer }: { readonly customer: Customer }) {
  const { mayChange } = useLedger();
  const [isOpen, setIsOpen] = useState(false);
  return (
    <li className="border-b px-3 py-3 last:border-b-0">
      <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
        <div className="min-w-48 flex-1">
          <h3 className="truncate font-medium">{customer.name}</h3>
          <p className="wrap-anywhere text-muted">{termsText(customer.termsDays)}, {customer.email ?? "no email"}</p>
        </div>
        {mayChange && !isOpen && <Button aria-label={`Change ${customer.name}`} onClick={() => setIsOpen(true)}>Change</Button>}
      </div>
      {isOpen && <Terms customer={customer} onDone={() => setIsOpen(false)} />}
    </li>
  );
}

function Terms({ customer, onDone }: { readonly customer: Customer; readonly onDone: () => void }) {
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
    <form onSubmit={save} noValidate className="mt-4 max-w-lg space-y-4">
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
