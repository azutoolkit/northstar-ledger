"use client";

import { Plus, X } from "lucide-react";
import { type FormEvent, useState } from "react";
import { today } from "@/data/clock";
import { type TypedBill, useWork } from "@/data/use-work";
import { AccountOptions } from "@/features/shared/account-options";
import { Money } from "@/features/shared/money";
import { type AccountCode, type Chart, billableAccounts, findAccount, isAccountCode } from "@/ledger/accounts";
import { type Books, findById } from "@/ledger/books";
import { addDays, isIsoDate } from "@/ledger/calendar";
import { type Cents, ZERO, parseMoney, sumBy } from "@/ledger/money";
import { differInForm, findCompany } from "@/ledger/names";
import { recentBills } from "@/ledger/policy";
import { MOST_PARTS } from "@/ledger/splitting";
import { Button, IconButton } from "@/ui/button";
import { Field } from "@/ui/field";
import { DrawerLayout } from "@/ui/sheet";

const NEW_VENDOR = "new";
/** What the server gives a bill of a vendor whose days to pay nobody entered. */
const USUAL_DAYS = 30;

interface Line {
  readonly key: string;
  readonly description: string;
  readonly amount: string;
  readonly account: AccountCode | "";
}

const blank = (account: AccountCode | "" = ""): Line => ({ key: crypto.randomUUID(), description: "", amount: "", account });

type ReadLine = { readonly description: string; readonly amount: Cents; readonly account: AccountCode };

function readLine({ description, amount: text, account }: Line): ReadLine | string {
  const amount = parseMoney(text);
  if (!description.trim()) return "Say what each line is for.";
  if (!amount) return "Enter an amount like 1,250.00 on each line.";
  return account === "" ? "Choose an account for each line." : { description: description.trim(), amount, account };
}

function useBill(books: Books, vendorId: string) {
  const billable = billableAccounts(books.accounts);
  /** An account is suggested from the vendor's last bill, where nothing was chosen. */
  const usual = (id: string): AccountCode | "" => {
    const last = recentBills(books, id)[0]?.account;
    return last && findAccount(billable, last) ? last : "";
  };
  const [vendor, setVendor] = useState({ id: vendorId, name: "" });
  const [number, setNumber] = useState("");
  const [billDate, setBillDate] = useState<string>(today());
  /** Empty while it follows from the vendor's days to pay. */
  const [typedDue, setTypedDue] = useState("");
  const [lines, setLines] = useState<readonly Line[]>(() => [blank(usual(vendorId))]);

  const isNew = vendor.id === NEW_VENDOR;
  const known = isNew ? undefined : findById(books.vendors, vendor.id);
  const follows = isIsoDate(billDate) ? addDays(billDate, known?.termsDays ?? USUAL_DAYS) : "";
  const dueDate = typedDue || follows;
  const read = lines.map(readLine);
  const whole = read.filter((line) => typeof line !== "string");
  const problem = !known && !(isNew && vendor.name.trim())
    ? "Choose the vendor."
    : !number.trim()
      ? "Enter the number of the bill."
      : !isIsoDate(billDate) || !isIsoDate(dueDate)
        ? "Enter both dates."
        : dueDate < billDate
          ? "The bill is due before its date."
          : (read.find((line) => typeof line === "string") ?? null);
  const bill: TypedBill | null = problem === null && isIsoDate(billDate)
    ? { vendor: known ? { id: known.id } : { name: vendor.name.trim() }, number: number.trim(), billDate, ...(isIsoDate(typedDue) ? { dueDate: typedDue } : {}), lines: whole }
    : null;
  return {
    billable, vendor, isNew, number, billDate, dueDate, follows, lines, problem, bill, setNumber, setBillDate, setTypedDue,
    total: sumBy(lines, ({ amount }) => parseMoney(amount) ?? ZERO),
    nameVendor: (name: string) => setVendor({ id: NEW_VENDOR, name }),
    chooseVendor: (id: string) => {
      setVendor({ id, name: "" });
      const account = usual(id);
      if (account) setLines((before) => before.map((line) => (line.account ? line : { ...line, account })));
    },
    setLine: (key: string, change: Partial<Line>) => setLines((before) => before.map((line) => (line.key === key ? { ...line, ...change } : line))),
    addLine: () => setLines((before) => [...before, blank(before.at(-1)?.account)]),
    removeLine: (key: string) => setLines((before) => before.filter((line) => line.key !== key)),
  };
}

interface NewBillProps {
  readonly books: Books;
  readonly vendorId?: string | undefined;
  readonly onDone: (number: string) => void;
}

/** A bill there is no document for. It goes the same way as an uploaded one, and a person always looks at it. */
export function NewBill({ books, vendorId = "", onDone }: NewBillProps) {
  const work = useWork();
  const draft = useBill(books, vendorId);
  const { vendor, isNew, number, billDate, dueDate, follows, problem, bill, total } = draft;
  // The same one for every try, so that sending twice adds one bill.
  const [mark] = useState(() => crypto.randomUUID());
  const [wasSent, setWasSent] = useState(false);
  const [refusal, setRefusal] = useState<string | null>(null);
  const [isBusy, setBusy] = useState(false);

  const submit = async (event: FormEvent) => {
    event.preventDefault();
    setWasSent(true);
    if (!bill || !work) return;
    setBusy(true);
    const result = await work.ask((client, by) => client.typeBill({ ...by, mark, bill }));
    setBusy(false);
    if (result.ok) onDone(bill.number);
    else setRefusal(result.error.message);
  };

  return (
    <DrawerLayout title="Type in a bill" subtitle="For a bill you have no file of">
      <form noValidate onSubmit={(event) => void submit(event)} className="mt-2 grid grid-cols-2 gap-x-3 gap-y-4">
        <div className="col-span-2">
          <Field label="Vendor">
            {(control) => (
              <select {...control} autoFocus={vendorId === ""} value={vendor.id} onChange={(event) => draft.chooseVendor(event.target.value)}>
                <option value="">Choose a vendor</option>
                <option value={NEW_VENDOR}>A new vendor</option>
                {books.vendors.toSorted((a, b) => a.name.localeCompare(b.name)).map(({ id, name }) => <option key={id} value={id}>{name}</option>)}
              </select>
            )}
          </Field>
        </div>
        {isNew && (
          <div className="col-span-2">
            <Field label="Name of the new vendor">{(control) => <input {...control} autoComplete="off" maxLength={200} value={vendor.name} onChange={(event) => draft.nameVendor(event.target.value)} />}</Field>
            <p role="status" className="mt-2 text-pretty empty:hidden">{nearNote(books, vendor.name)}</p>
          </div>
        )}
        <div className="col-span-2">
          <Field label="Bill number">{(control) => <input {...control} autoFocus={vendorId !== ""} autoComplete="off" maxLength={60} value={number} onChange={(event) => draft.setNumber(event.target.value)} />}</Field>
        </div>
        <Field label="Dated">{(control) => <input {...control} type="date" value={billDate} onChange={(event) => draft.setBillDate(event.target.value)} />}</Field>
        <Field label="Due">{(control) => <input {...control} type="date" value={dueDate} onChange={(event) => draft.setTypedDue(event.target.value === follows ? "" : event.target.value)} />}</Field>
        <Lines draft={draft} />
        <p className="col-span-2 flex justify-between border-t pt-3 text-base font-medium"><span>Total</span><Money amount={total} /></p>
        <p role="alert" className="col-span-2 text-pretty text-stop empty:hidden">{wasSent ? (problem ?? refusal) : null}</p>
        <div className="col-span-2 flex justify-end"><Button type="submit" variant="primary" disabled={isBusy}>Send to the queue</Button></div>
      </form>
      <p className="mt-6 text-pretty text-muted">
        It is checked like an uploaded bill, and never posted before somebody approves it. If you have the file, add it in the queue instead: it then stays with the bill.
      </p>
    </DrawerLayout>
  );
}

function nearNote(books: Books, name: string): string | null {
  const known = name.trim() ? findCompany(books.vendors, name) : undefined;
  if (known) return `You have ${known.name} already, and this bill goes to them.`;
  const near = books.vendors.find((vendor) => differInForm(vendor.name, name));
  return near ? `You also have ${near.name}. Go on only if this is another company.` : null;
}

const CONTROL = "h-9 rounded-lg border border-line-strong bg-canvas px-3 transition hover:border-muted";

function Lines({ draft: { billable, lines, setLine, addLine, removeLine } }: { readonly draft: ReturnType<typeof useBill> }) {
  return (
    <fieldset className="col-span-2">
      <legend className="mb-1.5 text-muted">What it is for</legend>
      <ul className="space-y-4">
        {lines.map((line, index) => (
          <LineFields key={line.key} line={line} index={index} billable={billable} onChange={(change) => setLine(line.key, change)} onRemove={lines.length > 1 ? () => removeLine(line.key) : undefined} />
        ))}
      </ul>
      <Button variant="ghost" onClick={addLine} disabled={lines.length >= MOST_PARTS} className="mt-2 -ml-2">
        <Plus aria-hidden className="size-4" />
        Add line
      </Button>
    </fieldset>
  );
}

interface LineFieldsProps {
  readonly line: Line;
  readonly index: number;
  readonly billable: Chart;
  readonly onChange: (change: Partial<Line>) => void;
  readonly onRemove: (() => void) | undefined;
}

function LineFields({ line, index, billable, onChange, onRemove }: LineFieldsProps) {
  const at = index + 1;
  return (
    <li className="grid grid-cols-[1fr_7rem] gap-2">
      <div className="col-span-2 flex items-center gap-2">
        <input
          aria-label={`Description ${at}`} placeholder="Repair of the roof" autoComplete="off" maxLength={200} value={line.description} className={`${CONTROL} min-w-0 flex-1`}
          onChange={(event) => onChange({ description: event.target.value })}
        />
        {onRemove && <IconButton label={`Remove line ${at}`} onClick={onRemove}><X aria-hidden className="size-4" /></IconButton>}
      </div>
      <select
        aria-label={`Account ${at}`} value={line.account} className={`${CONTROL} min-w-0`}
        onChange={({ target: { value } }) => onChange({ account: isAccountCode(value) ? value : "" })}
      >
        <option value="">Choose an account</option>
        <AccountOptions accounts={billable} />
      </select>
      <input
        aria-label={`Amount ${at}`} placeholder="0.00" inputMode="decimal" autoComplete="off" value={line.amount} className={`${CONTROL} figures text-right`}
        onChange={(event) => onChange({ amount: event.target.value })}
      />
    </li>
  );
}
