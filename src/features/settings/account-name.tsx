"use client";

import { type FormEvent, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import type { Account } from "@/ledger/accounts";
import { LONGEST_ACCOUNT_NAME } from "@/ledger/own-accounts";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { useToasts } from "@/ui/toast";

export function AccountName({ account, onDone }: { readonly account: Account; readonly onDone: () => void }) {
  const { run } = useLedger();
  const { show } = useToasts();
  const [name, setName] = useState(account.name);
  const [problem, setProblem] = useState<string>();
  const save = (event: FormEvent) => {
    event.preventDefault();
    const result = run({ type: "change_account", code: account.code, name });
    if (!result.ok) return setProblem(result.error.message);
    show({ text: `${account.code} is renamed` });
    onDone();
  };
  return (
    <form onSubmit={save} noValidate className="mt-4 max-w-md space-y-4">
      <Field label={`Name of ${account.code}`} error={problem}>
        {(control) => <input {...control} autoComplete="off" autoFocus maxLength={LONGEST_ACCOUNT_NAME} value={name} onChange={(event) => setName(event.target.value)} />}
      </Field>
      <p className="text-pretty text-muted">Statements of earlier months show the new name, too. Their amounts stay.</p>
      <div className="flex gap-2">
        <Button type="submit" variant="primary">Save</Button>
        <Button variant="ghost" onClick={onDone}>Cancel</Button>
      </div>
    </form>
  );
}
