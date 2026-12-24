"use client";

import { BILLABLE_ACCOUNTS } from "@/ledger/accounts";
import { Field } from "@/ui/field";
import type { Draft } from "./use-draft";

export function EditForm({ draft }: { readonly draft: Draft }) {
  const { typed, errors, set } = draft;
  return (
    <div className="grid grid-cols-2 gap-x-3 gap-y-4 pt-1 pb-1">
      <Field label="Amount" error={errors.amount}>
        {({ className, ...control }) => (
          <input {...control} autoFocus inputMode="decimal" autoComplete="off" value={typed.amount} onChange={(event) => set("amount", event.target.value)} className={`${className} figures text-right`} />
        )}
      </Field>
      <Field label="Account">
        {(control) => (
          <select {...control} value={typed.account} onChange={(event) => set("account", event.target.value)}>
            {BILLABLE_ACCOUNTS.map((account) => (
              <option key={account.code} value={account.code}>
                {account.code} {account.name}
              </option>
            ))}
          </select>
        )}
      </Field>
      <Field label="Posting date" error={errors.postingDate}>
        {(control) => <input {...control} type="date" value={typed.postingDate} onChange={(event) => set("postingDate", event.target.value)} />}
      </Field>
      <Field label="Due date" error={errors.dueDate}>
        {(control) => <input {...control} type="date" value={typed.dueDate} onChange={(event) => set("dueDate", event.target.value)} />}
      </Field>
    </div>
  );
}
