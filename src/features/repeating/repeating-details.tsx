"use client";

import { type FormEvent, useRef, useState } from "react";
import { today } from "@/data/clock";
import { useSession } from "@/data/session";
import { useLedger } from "@/data/use-ledger";
import { type Books, customerName, findById, personName } from "@/ledger/books";
import { invoiceTotal } from "@/ledger/invoices";
import { checkOwnersLimit } from "@/ledger/limits";
import { RHYTHMS, type RepeatingInvoice, type RepeatingTerms, daysAhead, repeatingStatus } from "@/ledger/repeating";
import { percent } from "@/features/invoices/describe";
import { ItemFields } from "@/features/invoices/item-fields";
import { Confirm } from "@/features/shared/confirm";
import { mediumDate } from "@/features/shared/format";
import { Missing } from "@/features/shared/missing";
import { Money } from "@/features/shared/money";
import { Button } from "@/ui/button";
import { Field, Switch } from "@/ui/field";
import { DrawerLayout } from "@/ui/sheet";
import { RHYTHM_NAMES } from "./describe";
import { useRepeatingCommands } from "./use-repeating-commands";
import { useRepeatingDraft } from "./use-repeating-draft";

/** The address of one that does not exist yet. */
export const NEW_REPEATING = "new";

interface RepeatingDetailsProps {
  readonly books: Books;
  readonly id: string;
  /** Who a new one is for, where that is known. */
  readonly customerId?: string;
  readonly onDone: () => void;
}

export function RepeatingDetails({ books, id, customerId, onDone }: RepeatingDetailsProps) {
  const repeating = findById(books.repeating, id);
  if (id !== NEW_REPEATING && (!repeating || repeating.stopped)) return <Missing state="ready" title="This repeating invoice was stopped" />;
  // A new version is a new review, as with a draft.
  return <RepeatingForm key={`${id}-${repeating?.revision ?? 0}`} books={books} repeating={repeating} customerId={customerId} onDone={onDone} />;
}

interface RepeatingFormProps {
  readonly books: Books;
  readonly repeating: RepeatingInvoice | undefined;
  readonly customerId: string | undefined;
  readonly onDone: () => void;
}

function RepeatingForm({ books, repeating, customerId, onDone }: RepeatingFormProps) {
  const { mayChange } = useLedger();
  const { actor } = useSession();
  const send = useRepeatingCommands();
  const { typed, terms, errors, set } = useRepeatingDraft(books, repeating, customerId);
  const [newId] = useState(() => crypto.randomUUID());
  const [tried, setTried] = useState(false);
  const [isStopping, setStopping] = useState(false);
  const form = useRef<HTMLFormElement>(null);
  const isDone = useRef(false);
  const on = { repeatingId: repeating?.id ?? newId, revision: repeating?.revision ?? 0 };
  const problem = typed.sends ? whyNotSent(books, typed.customerId, terms, actor.id) : undefined;

  // The sheet stays up while it slides away; a second press must not send twice.
  const finish = (command: Parameters<typeof send>[0]) => {
    if (isDone.current || !send(command)) return;
    isDone.current = true;
    onDone();
  };
  const save = (event: FormEvent) => {
    event.preventDefault();
    if (terms && !problem) return finish({ type: "save_repeating", ...on, terms });
    setTried(true);
    requestAnimationFrame(() => form.current?.querySelector<HTMLElement>("[aria-invalid=true]")?.focus());
  };

  const footer = isStopping ? (
    <Confirm text="It bills nothing any more. The invoices it wrote stay." label="Stop it" onCancel={() => setStopping(false)} onConfirm={() => finish({ type: "stop_repeating", ...on })} />
  ) : (
    <div className="flex flex-wrap gap-2">
      <Button type="submit" form="repeating-form" variant="primary" className="flex-1">Save</Button>
      {repeating?.nextOn && <Button onClick={() => finish({ type: "pause_repeating", ...on })}>Pause</Button>}
      {repeating?.paused && <Button onClick={() => finish({ type: "resume_repeating", ...on })}>Resume</Button>}
      {repeating && <Button variant="danger" onClick={() => setStopping(true)}>Stop</Button>}
    </div>
  );

  return (
    <DrawerLayout
      title={repeating ? customerName(books, repeating.customerId) : "Repeating invoice"}
      subtitle={repeating ? `${repeatingStatus(repeating)}, set up by ${personName(books, repeating.preparedBy)}` : "The same invoice again on every one of its days"}
      footer={mayChange ? footer : undefined}
    >
      <form id="repeating-form" ref={form} noValidate onSubmit={save}>
        <fieldset disabled={!mayChange} className="contents">
          <div className="grid grid-cols-2 gap-x-3 gap-y-4 pt-1">
            <Field label="Customer" error={tried ? errors.customerId : undefined}>
              {(control) => (
                <select {...control} value={typed.customerId} onChange={(event) => set({ customerId: event.target.value })}>
                  <option value="" disabled>Choose a customer</option>
                  {books.customers.map(({ id, name }) => <option key={id} value={id}>{name}</option>)}
                </select>
              )}
            </Field>
            <Field label="How often">
              {(control) => (
                <select {...control} value={typed.every} onChange={(event) => { const every = RHYTHMS.find((one) => one === event.target.value); if (every) set({ every }); }}>
                  {RHYTHMS.map((every) => <option key={every} value={every}>{RHYTHM_NAMES[every]}</option>)}
                </select>
              )}
            </Field>
            <Field label="First day" error={errors.firstDay}>
              {(control) => <input {...control} type="date" value={typed.firstDay} onChange={(event) => set({ firstDay: event.target.value })} />}
            </Field>
            <Field label="Last day, if there is one" error={errors.lastDay}>
              {(control) => <input {...control} type="date" value={typed.lastDay} onChange={(event) => set({ lastDay: event.target.value })} />}
            </Field>
          </div>
          <ItemFields books={books} items={typed.items} errors={errors.items} showErrors={tried} onChange={(items) => set({ items })} />
          {books.policy.salesTaxBps > 0 && (
            <Switch label={`Charge ${percent(books.policy.salesTaxBps)} sales tax`} className="-mx-2.5 mt-4" checked={typed.taxed} onChange={(event) => set({ taxed: event.target.checked })} />
          )}
          <Switch label="Finalize and mail it without asking" className="-mx-2.5 mt-1" checked={typed.sends} aria-describedby="how-it-goes-out" onChange={(event) => set({ sends: event.target.checked })} />
          <p id="how-it-goes-out" className={problem ? "mt-1 text-pretty text-stop" : "mt-1 text-pretty text-muted"}>
            {problem ?? (typed.sends ? "Each one goes to the customer on its day. If that cannot be, it stays a draft, and Overview says why." : "Each one waits as a draft until somebody finalizes it.")}
          </p>
        </fieldset>
      </form>
      {terms ? <Ahead terms={terms} from={repeating?.nextOn ?? today()} /> : <p className="mt-5 border-t pt-4 text-muted">The days and the total appear once every field is filled in.</p>}
    </DrawerLayout>
  );
}

/** Why the server would refuse to let this go out by itself, as far as that is known yet. */
function whyNotSent(books: Books, customerId: string, terms: RepeatingTerms | null, actorId: string): string | undefined {
  const customer = findById(books.customers, customerId);
  if (customer && !customer.email) return "This customer has no email address, so nothing can be sent.";
  const allowed = terms ? checkOwnersLimit(books, actorId, invoiceTotal(terms)) : undefined;
  return allowed && !allowed.ok ? allowed.error.message : undefined;
}

function Ahead({ terms, from }: { readonly terms: RepeatingTerms; readonly from: ReturnType<typeof today> }) {
  const days = daysAhead(terms, from, 3);
  return (
    <dl className="mt-5 grid grid-cols-[1fr_auto] gap-y-2 border-t pt-4">
      <dt className="font-medium">Each invoice</dt>
      <dd className="text-right font-medium"><Money amount={invoiceTotal(terms)} /></dd>
      <dt className="text-muted">The next days</dt>
      <dd className="figures text-right">{days.map((day) => <span key={day} className="block">{mediumDate(day)}</span>)}</dd>
    </dl>
  );
}
