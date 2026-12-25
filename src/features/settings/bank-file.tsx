"use client";

import { useQuery, useQueryClient } from "@tanstack/react-query";
import { type FormEvent, useMemo, useState } from "react";
import { type BankFileDetails, type BankFileShown, bankFileOf } from "@/data/bank-file";
import { useSession } from "@/data/session";
import { BOOKS_KEY } from "@/data/use-ledger";
import { Trouble } from "@/features/account/parts";
import { useAsking } from "@/features/account/use-asking";
import { Facts } from "@/features/shared/facts";
import { mediumDate } from "@/features/shared/format";
import { Group } from "@/features/shared/group";
import { type AccountKind, isAccountNumber, isRoutingNumber } from "@/ledger/bank-file";
import { Button } from "@/ui/button";
import { Field, Segmented, Switch } from "@/ui/field";
import { Skeleton } from "@/ui/states";
import { useToasts } from "@/ui/toast";

const KEY = ["bank-file"] as const;
const compact = (text: string): string => text.replace(/[\s-]/g, "");
const isId = (text: string): boolean => /^[A-Za-z0-9]{1,10}$/.test(compact(text));

/** What the company's bank told it to write into the files it uploads. */
export function BankFileSettings() {
  const { actor, company } = useSession();
  const client = useMemo(() => bankFileOf(actor.id), [actor.id]);
  const queries = useQueryClient();
  const { show } = useToasts();
  const { busy, problem, ask } = useAsking();
  const [isEditing, setEditing] = useState(false);
  const { data: shown, isError, refetch } = useQuery({ queryKey: [...KEY, actor.id], queryFn: client.read });

  const save = async (details: BankFileDetails) => {
    const isSaved = await ask(async () => void queries.setQueryData([...KEY, actor.id], await client.save(details)));
    if (!isSaved) return;
    setEditing(false);
    show({ text: "Bank file set up" });
    // Whether bills can be paid with a file is part of the books.
    void queries.invalidateQueries({ queryKey: BOOKS_KEY });
  };

  return (
    <Group title="Paying vendors" aside={shown && !isEditing && <Button onClick={() => setEditing(true)}>Change</Button>}>
      <div className="max-w-xl space-y-4 px-3">
        <p className="text-pretty text-muted">
          Northstar writes a file with your payments, and you upload it at your bank. The format is NACHA, which most banks in the United States take. Ask yours to turn on ACH origination by file, and for the numbers below.
        </p>
        {isEditing ? (
          <Details shown={shown ?? null} company={company} busy={busy} onSave={(details) => void save(details)} onCancel={() => setEditing(false)} />
        ) : shown ? (
          <Shown settings={shown} />
        ) : isError ? (
          <div className="flex items-center gap-4"><p className="text-stop">These settings could not be read.</p><Button onClick={() => void refetch()}>Try again</Button></div>
        ) : shown === null ? (
          <Button onClick={() => setEditing(true)}>Set up the bank file</Button>
        ) : (
          <Skeleton className="w-52" />
        )}
        <Trouble problem={problem} />
      </div>
    </Group>
  );
}

function Shown({ settings }: { readonly settings: BankFileShown }) {
  return (
    <Facts
      items={[
        ["Bank", `${settings.bankName}, ${settings.routing}`],
        ["Origin", <span key="origin" className="figures">{settings.originId}</span>],
        ["Company", <span key="company">{settings.companyName}, <span className="figures">{settings.companyId}</span></span>],
        ["Your account", settings.balancedLast4 ? `Debited by the file, ending in ${settings.balancedLast4}` : "Debited by your bank"],
        ["Last changed", mediumDate(settings.savedAt)],
      ]}
    />
  );
}

interface DetailsProps {
  readonly shown: BankFileShown | null;
  readonly company: string;
  readonly busy: boolean;
  readonly onSave: (details: BankFileDetails) => void;
  readonly onCancel: () => void;
}

const FIELDS = [
  { name: "bankName", label: "Name of your bank", longest: 23, wrong: "Enter the name of your bank" },
  { name: "routing", label: "Routing number of your bank", longest: 11, wrong: "This is not the routing number of a bank" },
  { name: "originId", label: "Immediate origin", longest: 10, wrong: "Up to 10 letters and digits, from your bank" },
  { name: "companyId", label: "Company identification", longest: 10, wrong: "Up to 10 letters and digits, from your bank" },
  { name: "companyName", label: "Company name on statements", longest: 23, wrong: "Enter the name vendors know" },
] as const;

type Name = (typeof FIELDS)[number]["name"];

const isRight = (name: Name, text: string): boolean => (name === "routing" ? isRoutingNumber(compact(text)) : name === "originId" || name === "companyId" ? isId(text) : text.trim() !== "");

function Details({ shown, company, busy, onSave, onCancel }: DetailsProps) {
  const [texts, setTexts] = useState<Readonly<Record<Name, string>>>({
    bankName: shown?.bankName ?? "", routing: shown?.routing ?? "", originId: shown?.originId ?? "", companyId: shown?.companyId ?? "", companyName: shown?.companyName ?? company.slice(0, 23),
  });
  const [isBalanced, setBalanced] = useState(shown?.balancedLast4 !== undefined);
  const [number, setNumber] = useState("");
  const [kind, setKind] = useState<AccountKind>("CHECKING");
  const [isChecked, setChecked] = useState(false);
  const numberError = isBalanced && !isAccountNumber(compact(number)) ? "An account number has 4 to 17 digits" : undefined;

  const submit = (event: FormEvent) => {
    event.preventDefault();
    setChecked(true);
    if (numberError || FIELDS.some(({ name }) => !isRight(name, texts[name]))) return;
    const routing = compact(texts.routing);
    onSave({
      bankName: texts.bankName.trim(), routing, originId: compact(texts.originId), companyId: compact(texts.companyId), companyName: texts.companyName.trim(),
      ...(isBalanced ? { balancedBy: { routing, number: compact(number), kind } } : {}),
    });
  };
  return (
    <form noValidate onSubmit={submit} className="space-y-4">
      <div className="grid gap-x-3 gap-y-4 sm:grid-cols-2">
        {FIELDS.map(({ name, label, longest, wrong }) => (
          <Field key={name} label={label} error={isChecked && !isRight(name, texts[name]) ? wrong : undefined}>
            {(control) => <input {...control} autoComplete="off" maxLength={longest} value={texts[name]} onChange={(event) => setTexts((all) => ({ ...all, [name]: event.target.value }))} />}
          </Field>
        ))}
      </div>
      <div>
        <Switch className="-mx-2.5" label="The file also debits our account" checked={isBalanced} onChange={(event) => setBalanced(event.target.checked)} />
        <p className="mt-1 text-pretty text-muted">Turn this on only when your bank asks for a balanced file.</p>
      </div>
      {isBalanced && (
        <div className="space-y-4">
          <Field label={shown?.balancedLast4 ? `Your account number, again. It ended in ${shown.balancedLast4}` : "Your account number"} error={isChecked ? numberError : undefined}>
            {({ className, ...control }) => <input {...control} inputMode="numeric" autoComplete="off" maxLength={24} value={number} onChange={(event) => setNumber(event.target.value)} className={`${className} figures`} />}
          </Field>
          <Segmented label="Kind of account" value={kind} options={[{ value: "CHECKING", label: "Checking" }, { value: "SAVINGS", label: "Savings" }]} onChange={setKind} />
        </div>
      )}
      <div className="flex justify-end gap-2">
        <Button variant="ghost" onClick={onCancel}>Cancel</Button>
        <Button type="submit" variant="primary" disabled={busy}>Save bank file</Button>
      </div>
    </form>
  );
}
