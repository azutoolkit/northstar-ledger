"use client";

import { type FormEvent, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import { type AccountCategory, type AccountPurpose, categoryOf, isAccountCode } from "@/ledger/accounts";
import { LONGEST_ACCOUNT_NAME } from "@/ledger/own-accounts";
import { Button } from "@/ui/button";
import { Field, Switch } from "@/ui/field";
import { useToasts } from "@/ui/toast";

const PURPOSES: Partial<Record<AccountCategory, { readonly purpose: AccountPurpose; readonly label: string }>> = {
  Asset: { purpose: "LASTING", label: "Kept for years, like a vehicle" },
  Liability: { purpose: "LOAN", label: "A loan" },
};

const USES: Record<AccountCategory, string> = {
  Asset: "An asset, for bills and opening balances.",
  Liability: "A liability, for bank transactions and opening balances.",
  Equity: "Equity, for bank transactions and opening balances.",
  Revenue: "Revenue, for invoice items and bank transactions.",
  Expense: "An expense, for bills and bank transactions.",
};

export function NewAccount({ onDone }: { readonly onDone: () => void }) {
  const { run } = useLedger();
  const { show } = useToasts();
  const [code, setCode] = useState("");
  const [name, setName] = useState("");
  const [isSpecial, setIsSpecial] = useState(false);
  const [problem, setProblem] = useState<string>();
  const typed = code.trim();
  const kind = isAccountCode(typed) ? categoryOf(typed) : undefined;
  const special = kind && PURPOSES[kind];
  const save = (event: FormEvent) => {
    event.preventDefault();
    const result = run({ type: "add_account", code: typed, name, ...(special && isSpecial ? { purpose: special.purpose } : {}) });
    if (!result.ok) return setProblem(result.error.message);
    show({ text: `${result.value.kind === "account_added" ? result.value.account.name : typed} is added` });
    onDone();
  };
  return (
    <form onSubmit={save} noValidate className="space-y-4 p-5">
      <div className="grid grid-cols-[7rem_1fr] gap-x-3">
        <Field label="Number">
          {({ className, ...control }) => <input {...control} inputMode="numeric" autoComplete="off" autoFocus maxLength={6} value={code} onChange={(event) => setCode(event.target.value)} className={`${className} figures`} />}
        </Field>
        <Field label="Name">
          {(control) => <input {...control} autoComplete="off" maxLength={LONGEST_ACCOUNT_NAME} value={name} onChange={(event) => setName(event.target.value)} />}
        </Field>
      </div>
      <p aria-live="polite" className="text-pretty text-muted">
        {kind ? USES[kind] : "4 to 6 digits. The first one says what it is: 1 asset, 2 liability, 3 equity, 4 revenue, 5 to 9 expense."} The number cannot be changed later.
      </p>
      {special && <Switch label={special.label} className="-mx-2.5" checked={isSpecial} onChange={(event) => setIsSpecial(event.target.checked)} />}
      <p role="alert" className="text-stop empty:hidden">{problem}</p>
      <div className="flex gap-2">
        <Button type="submit" variant="primary">Add account</Button>
        <Button variant="ghost" onClick={onDone}>Cancel</Button>
      </div>
    </form>
  );
}
