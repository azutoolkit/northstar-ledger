"use client";

import { Plus, Split, X } from "lucide-react";
import { useId } from "react";
import { useChart } from "@/data/use-ledger";
import { AccountOptions } from "@/features/shared/account-options";
import { type AccountCode, billableAccounts, isAccountCode } from "@/ledger/accounts";
import { Button, IconButton } from "@/ui/button";
import { cx } from "@/ui/cx";
import { Field } from "@/ui/field";
import type { Draft } from "./use-draft";

function Options({ chosen }: { readonly chosen: AccountCode }) {
  const all = useChart();
  return <AccountOptions accounts={billableAccounts(all)} all={all} chosen={chosen} />;
}

export function EditForm({ draft }: { readonly draft: Draft }) {
  const { what, typed, errors, set, addPart } = draft;
  const isSplit = typed.parts.length > 0;
  return (
    <div className="grid grid-cols-2 gap-x-3 gap-y-4 pt-1 pb-1">
      <div className={cx(isSplit && "col-span-2")}>
        <Field label="Amount" error={errors.amount}>
          {({ className, ...control }) => (
            <input {...control} autoFocus inputMode="decimal" autoComplete="off" value={typed.amount} onChange={(event) => set("amount", event.target.value)} className={cx(className, "figures text-right")} />
          )}
        </Field>
      </div>
      {!isSplit && (
        <Field label="Account">
          {(control) => (
            <select {...control} value={typed.account} onChange={(event) => set("account", event.target.value)}>
              <Options chosen={typed.account} />
            </select>
          )}
        </Field>
      )}
      <div className="col-span-2">
        {isSplit ? (
          <Parts draft={draft} />
        ) : (
          <Button variant="ghost" onClick={addPart} className="-ml-2">
            <Split aria-hidden className="size-4" />
            Split over several accounts
          </Button>
        )}
      </div>
      <Field label="Posting date" error={errors.postingDate}>
        {(control) => <input {...control} type="date" value={typed.postingDate} onChange={(event) => set("postingDate", event.target.value)} />}
      </Field>
      {what === "bill" && (
        <Field label="Due date" error={errors.dueDate}>
          {(control) => <input {...control} type="date" value={typed.dueDate} onChange={(event) => set("dueDate", event.target.value)} />}
        </Field>
      )}
    </div>
  );
}

const CONTROL = "h-9 rounded-lg border border-line-strong bg-canvas px-3 transition hover:border-muted";

function Parts({ draft: { typed, errors, setPart, addPart, removePart, mayAddPart } }: { readonly draft: Draft }) {
  const statusId = useId();
  return (
    <fieldset aria-describedby={statusId}>
      <legend className="mb-1.5 text-muted">Accounts</legend>
      <ul className="space-y-2">
        {typed.parts.map((part, index) => (
          <li key={part.key} className="flex items-center gap-2">
            <select
              aria-label={`Account ${index + 1}`} value={part.account} className={cx(CONTROL, "min-w-0 flex-1")}
              onChange={({ target: { value } }) => isAccountCode(value) && setPart(part.key, { account: value })}
            >
              <Options chosen={part.account} />
            </select>
            <input
              aria-label={`Amount ${index + 1}`} inputMode="decimal" autoComplete="off" value={part.amount} className={cx(CONTROL, "figures w-28 text-right")}
              onChange={(event) => setPart(part.key, { amount: event.target.value })}
            />
            <IconButton label={`Remove account ${index + 1}`} onClick={() => removePart(part.key)}>
              <X aria-hidden className="size-4" />
            </IconButton>
          </li>
        ))}
      </ul>
      <div className="mt-2 flex items-center justify-between gap-4">
        <Button variant="ghost" onClick={addPart} disabled={!mayAddPart} className="-ml-2">
          <Plus aria-hidden className="size-4" />
          Add account
        </Button>
        <p id={statusId} role="status" className={cx("text-right", errors.parts ? "text-stop" : "text-muted")}>
          {errors.parts ?? "All of it is assigned"}
        </p>
      </div>
    </fieldset>
  );
}
