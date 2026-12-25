"use client";

import { useChart } from "@/data/use-ledger";
import { type FormEvent, type ReactNode, useCallback, useRef, useState } from "react";
import { longDate } from "@/features/shared/format";
import { JournalPreview } from "@/features/shared/journal-preview";
import { type AccountCategory, type AccountCode, categoryOf, findAccount, typedAccounts } from "@/ledger/accounts";
import { isIsoDate, monthName } from "@/ledger/calendar";
import { ZERO, cents, formatMoney } from "@/ledger/money";
import type { OpeningState } from "@/ledger/opening";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { EmptyState } from "@/ui/states";
import { Documents } from "./documents";
import { type Reading, type Typed, balanceWithEquity, blank, read } from "./draft";
import { useOpeningCommands } from "./use-opening-commands";

/** What was typed, for as long as the page is open: also after posting, so that taking back is no reason to type it again. */
let unsaved: Typed | undefined;

const GROUPS: readonly { readonly title: string; readonly holds: readonly AccountCategory[]; readonly hint?: string }[] = [
  { title: "What the company has", holds: ["Asset"] },
  { title: "What it owes", holds: ["Liability"], hint: "Unpaid bills are above." },
  { title: "What is left for its owners", holds: ["Equity"] },
  { title: "This year so far", holds: ["Revenue", "Expense"], hint: "Only when your year began before the month you start with." },
];

export function OpeningForm({ state }: { readonly state: OpeningState }) {
  const [first] = state.months;
  if (!first) {
    return <EmptyState title="It is too late for opening balances">These books go back further than they could. A locked month, or something dated more than a year ago, is in the way.</EmptyState>;
  }
  return <Form months={state.months} first={first} nextInvoice={state.nextInvoice} />;
}

function Part({ title, children, hint }: { readonly title: string; readonly hint?: ReactNode; readonly children: ReactNode }) {
  return (
    <section className="border-b px-3 py-8 first:pt-0 last:border-b-0">
      <h2 className="text-base font-medium">{title}</h2>
      {hint && <p className="mt-1 max-w-xl text-pretty text-muted">{hint}</p>}
      <div className="mt-4">{children}</div>
    </section>
  );
}

interface FormProps {
  readonly months: OpeningState["months"];
  readonly first: OpeningState["months"][number];
  readonly nextInvoice: number;
}

function Form({ months, first, nextInvoice }: FormProps) {
  const [typed, setTyped] = useState<Typed>(() => unsaved ?? blank(first, nextInvoice));
  const [tried, setTried] = useState(false);
  const accounts = useChart();
  const { busy, post } = useOpeningCommands();
  const form = useRef<HTMLFormElement>(null);
  const start = months.find((month) => month === typed.start) ?? first;
  const reading = read(accounts, typed, start);
  const hasEquity = findAccount(typedAccounts(accounts), "3010") !== undefined;
  const { errors, lines, difference, given } = reading;

  const change = useCallback((next: (before: Typed) => Typed) => {
    setTyped((before) => {
      unsaved = next(before);
      return unsaved;
    });
  }, []);

  const submit = (event: FormEvent) => {
    event.preventDefault();
    setTried(true);
    if (given && difference === ZERO) void post(given);
    else requestAnimationFrame(() => form.current?.querySelector<HTMLElement>("[aria-invalid=true]")?.focus());
  };

  return (
    <form ref={form} noValidate onSubmit={submit}>
      <Part title="Where these books begin" hint="Everything below is as it was at the start of this day, before anything happened on it.">
        <div className="grid max-w-xl gap-x-3 gap-y-4 sm:grid-cols-3">
          <Field label="First month">
            {(control) => (
              <select {...control} value={start} onChange={(event) => { const { value } = event.target; if (isIsoDate(value)) change((before) => ({ ...before, start: value })); }}>
                {months.map((month) => <option key={month} value={month}>{monthName(month)}</option>)}
              </select>
            )}
          </Field>
          <Field label="Bank balance" error={tried ? errors.bank : undefined}>
            {(control) => <input {...control} inputMode="decimal" autoComplete="off" placeholder="0.00" value={typed.bank} onChange={(event) => { const bank = event.target.value; change((before) => ({ ...before, bank })); }} />}
          </Field>
          <Field label="Next invoice number" error={tried ? errors.nextInvoice : undefined}>
            {(control) => <input {...control} inputMode="numeric" autoComplete="off" value={typed.nextInvoice} onChange={(event) => { const next = event.target.value; change((before) => ({ ...before, nextInvoice: next })); }} />}
          </Field>
        </div>
      </Part>
      <Part
        title="Invoices still open"
        hint="With what each customer still owed on that day. Money that was on its way to the bank counts as still owed: record the payment when it arrives."
      >
        <Documents kind="invoices" documents={typed.invoices} errors={tried ? errors.invoices : undefined} onChange={change} />
      </Part>
      <Part
        title="Bills not paid yet"
        hint="With what the company still owed. A payment that had not left the bank by then counts as unpaid."
      >
        <Documents kind="bills" documents={typed.bills} errors={tried ? errors.bills : undefined} onChange={change} />
      </Part>
      <Part title="Everything else" hint={`From the balance sheet or trial balance of your old books on ${longDate(start)}. Leave out what is zero, and put a minus before a balance on the unusual side.`}>
        <Balances typed={typed} errors={tried ? errors.balances : {}} onChange={change} />
      </Part>
      <Part title="What this will post">
        {lines.length === 0 ? (
          <p className="text-muted">The entry appears as you type.</p>
        ) : (
          <div className="max-w-2xl">
            <JournalPreview caption="The opening entry" lines={lines} />
          </div>
        )}
        <Difference reading={reading} tried={tried} onEquity={hasEquity ? () => change((before) => balanceWithEquity(before, difference)) : undefined} />
        <Button type="submit" variant="primary" className="mt-6" disabled={busy}>Post opening balances</Button>
      </Part>
    </form>
  );
}

function Difference({ reading: { difference, lines, given }, tried, onEquity }: { readonly reading: Reading; readonly tried: boolean; readonly onEquity: (() => void) | undefined }) {
  if (difference !== ZERO) {
    return (
      <div className="mt-5 flex max-w-2xl flex-wrap items-center justify-between gap-3">
        <p role={tried ? "alert" : undefined} className={`min-w-60 flex-1 text-pretty ${tried ? "text-stop" : "text-muted"}`}>
          {formatMoney(cents(Math.abs(difference)))} is missing among the {difference > 0 ? "credits" : "debits"}.
        </p>
        {onEquity && <Button onClick={onEquity}>Put it into Owner&rsquo;s Equity</Button>}
      </div>
    );
  }
  if (!tried) return null;
  if (!given) return <p role="alert" className="mt-5 text-pretty text-stop">Some fields above need another look.</p>;
  return lines.length === 0 ? <p role="alert" className="mt-5 text-stop">There is nothing to post yet.</p> : null;
}

interface BalancesProps {
  readonly typed: Typed;
  readonly errors: Reading["errors"]["balances"];
  readonly onChange: (next: (before: Typed) => Typed) => void;
}

function Balances({ typed, errors, onChange }: BalancesProps) {
  const accounts = typedAccounts(useChart());
  const set = (code: AccountCode, text: string) => onChange((before) => ({ ...before, balances: { ...before.balances, [code]: text } }));
  return (
    <div className="grid gap-x-10 gap-y-8 sm:grid-cols-2">
      {GROUPS.map(({ title, holds, hint }) => (
        <fieldset key={title}>
          <legend className="font-medium">{title}</legend>
          {hint && <p className="mt-0.5 text-pretty text-muted">{hint}</p>}
          <div className="mt-3 space-y-2">
            {accounts.filter(({ code }) => holds.includes(categoryOf(code))).map(({ code, name }) => (
              <div key={code}>
                <div className="flex items-center justify-between gap-4">
                  <label htmlFor={`opening-${code}`} className="text-muted">{name}</label>
                  <input
                    id={`opening-${code}`}
                    inputMode="decimal"
                    autoComplete="off"
                    placeholder="0.00"
                    aria-invalid={errors[code] !== undefined}
                    aria-describedby={errors[code] ? `opening-${code}-error` : undefined}
                    className="figures h-9 w-32 rounded-lg border border-line-strong bg-canvas px-3 text-right transition hover:border-muted aria-invalid:border-stop"
                    value={typed.balances[code] ?? ""}
                    onChange={(event) => set(code, event.target.value)}
                  />
                </div>
                {errors[code] && <p id={`opening-${code}-error`} className="mt-1 text-right text-stop">{errors[code]}</p>}
              </div>
            ))}
          </div>
        </fieldset>
      ))}
    </div>
  );
}
