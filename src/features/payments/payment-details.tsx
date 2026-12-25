"use client";

import Link from "next/link";
import { type FormEvent, type ReactNode, useState } from "react";
import { now, today } from "@/data/clock";
import { useSession } from "@/data/session";
import { useLedger } from "@/data/use-ledger";
import { usePaymentFile } from "@/data/use-payment-file";
import { type Books, personName, vendorName } from "@/ledger/books";
import { dateOf, isIsoDate, isPeriodOpen } from "@/ledger/calendar";
import { formatMoney } from "@/ledger/money";
import { type PaymentItem, type PaymentRun, movedVendors, needsSecond, totalOf } from "@/ledger/payment-runs";
import { Facts, Section } from "@/features/shared/facts";
import { dateTime, longDate, maskedAccount } from "@/features/shared/format";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { saveFile } from "@/ui/save-file";
import { DrawerLayout } from "@/ui/sheet";
import { useToasts } from "@/ui/toast";
import { PaymentStatusText } from "./payment-status";
import { PlaidNeed } from "./plaid-money";
import { usePaymentCommands } from "./use-payment-commands";
import { WAY_NAMES } from "./way-names";

interface PaymentDetailsProps {
  readonly books: Books;
  readonly run: PaymentRun;
}

/** Exactly what leaves, to whom, and who agreed to it. */
export function PaymentDetails({ books, run }: PaymentDetailsProps) {
  const { mayChange } = useLedger();
  const isPartly = new Set(run.items.map(({ status }) => status)).size > 1;
  const isOpen = run.status === "PREPARED" || run.status === "RELEASED";
  return (
    <DrawerLayout title={`Payment ${run.number}`} subtitle={WAY_NAMES[run.way]} footer={mayChange && isOpen && <NextStep key={run.revision} books={books} run={run} />}>
      <div className="mt-2 mb-6">
        <Money amount={totalOf(run)} className="text-figure font-medium" />
        <p className="mt-1"><PaymentStatusText run={run} /></p>
      </div>
      <Facts
        items={[
          ["Prepared by", `${personName(books, run.preparedBy)}, ${dateTime(run.preparedAt)}`],
          ...run.releases.map(({ by, at }, index) => [index === 0 ? "Released by" : "And by", `${personName(books, by)}, ${dateTime(at)}`] as const),
          ...(run.payOn ? ([["Bank pays on", longDate(run.payOn)]] as const) : []),
          ...(run.sentOn ? ([["Sent on", longDate(run.sentOn)]] as const) : []),
        ]}
      />
      <Section title={run.items.length === 1 ? "Bill" : "Bills"}>
        <ul className="space-y-3">
          {run.items.map((item) => <Item key={item.billId} books={books} item={item} isPartly={isPartly} />)}
        </ul>
      </Section>
    </DrawerLayout>
  );
}

const PARTLY = { OPEN: "Not sent yet", PAID: "Sent", DROPPED: "Called off, so the bill is still owed" } as const;
const ITEM_WORDS = { RETURNED: "Came back, so the bill is owed again", REFUSED: "Refused, so the bill is still owed" } as const;

interface ItemProps {
  readonly books: Books;
  readonly item: PaymentItem;
  /** Not the same happened to all of them. */
  readonly isPartly: boolean;
}

function Item({ books, item: { billId, vendorId, number, last4, amount, status, reason }, isPartly }: ItemProps) {
  return (
    <li className="flex items-baseline justify-between gap-4">
      <span className="min-w-0">
        <span className="block truncate">{vendorName(books, vendorId)}</span>
        <span className="block text-muted"><Link href={`/bills?bill=${billId}`} className={linkStyle}>Bill {number}</Link>, to {maskedAccount(last4)}</span>
        {status === "RETURNED" || status === "REFUSED"
          ? <span className="block text-pretty text-stop">{ITEM_WORDS[status]}{reason ? `: ${reason}` : ""}</span>
          : isPartly && <span className="block text-muted">{PARTLY[status]}</span>}
      </span>
      <Money amount={amount} />
    </li>
  );
}

function NextStep({ books, run }: PaymentDetailsProps) {
  const [isCancelling, setCancelling] = useState(false);
  if (isCancelling) return <Cancelling run={run} onBack={() => setCancelling(false)} />;
  const cancel = <Button variant="ghost" onClick={() => setCancelling(true)}>{run.status === "RELEASED" && run.way === "FILE" ? "Not used" : "Cancel payment"}</Button>;
  if (run.status === "PREPARED") return <Release books={books} run={run} cancel={cancel} />;
  return run.way === "FILE" ? <Uploaded books={books} run={run} cancel={cancel} /> : <Sending run={run} cancel={cancel} />;
}

/** Nobody has to do anything while all goes well. */
function Sending({ run, cancel }: { readonly run: PaymentRun; readonly cancel: ReactNode }) {
  return (
    <div className="space-y-3">
      <p className={run.trouble ? "text-pretty text-stop" : "text-pretty text-muted"}>{run.trouble ?? "What is open leaves by itself as soon as there is enough money at Plaid. You can close this."}</p>
      <div className="flex justify-end">{cancel}</div>
    </div>
  );
}

interface StepProps extends PaymentDetailsProps {
  readonly cancel: ReactNode;
}

function Release({ books, run, cancel }: StepProps) {
  const { actor, twoStep } = useSession();
  const send = usePaymentCommands();
  const [code, setCode] = useState("");
  const hasReleased = run.releases.some(({ by }) => by === actor.id);
  const [moved] = movedVendors(books, run);
  const isFirstOfTwo = run.releases.length === 0 && needsSecond(books, run, actor.id, now());
  const limit = formatMoney(books.policy.dualApprovalAbove);
  const why = moved
    ? `The bank details of ${moved.name} changed since. Cancel this payment and prepare it again.`
    : hasReleased
      ? "You released it. Somebody else has to do so too."
      : isFirstOfTwo
        ? totalOf(run) > books.policy.dualApprovalAbove
          ? `Above ${limit}, so somebody else has to release it too.`
          : `With what you released alone in the last 24 hours this is above ${limit}, so somebody else has to release it too.`
        : `Check the vendors and amounts. ${run.way === "FILE" ? "Then the file can go to your bank." : "Nobody can take this back once it is sent."}`;
  const submit = (event: FormEvent) => {
    event.preventDefault();
    send({ type: "release_payments", runId: run.id, revision: run.revision }, twoStep ? code.trim() : undefined);
  };
  const mayRelease = !moved && !hasReleased;
  return (
    <form noValidate onSubmit={submit} className="space-y-3">
      <p className={moved ? "text-pretty text-stop" : "text-pretty text-muted"}>{why}</p>
      {run.way === "PLAID" && !moved && <PlaidNeed books={books} amount={totalOf(run)} />}
      {twoStep && mayRelease && (
        <Field label="Code from your authenticator app">
          {({ className, ...control }) => (
            <input {...control} inputMode="numeric" autoComplete="one-time-code" maxLength={24} value={code} onChange={(event) => setCode(event.target.value)} className={`${className} figures`} />
          )}
        </Field>
      )}
      <div className="flex flex-wrap justify-end gap-2">
        {cancel}
        {mayRelease && <Button type="submit" variant="primary" disabled={twoStep && code.trim() === ""}>Release {formatMoney(totalOf(run))}</Button>}
      </div>
    </form>
  );
}

/** Asks for the file and hands it to the browser. Whoever has it can say next that it was uploaded. */
function useDownload(run: PaymentRun) {
  const ask = usePaymentFile();
  const { show } = useToasts();
  const [state, setState] = useState<"none" | "asking" | "here">("none");
  const download = async () => {
    setState("asking");
    const file = await ask(run.id);
    setState(file.ok ? "here" : "none");
    if (file.ok) saveFile(new Blob([file.value], { type: "text/plain" }), `payment-${run.number}.txt`);
    else show({ text: file.error.message, tone: "problem" });
  };
  return { state, download: () => void download() };
}

function Uploaded({ books, run, cancel }: StepProps) {
  const send = usePaymentCommands();
  const { state, download } = useDownload(run);
  const isHere = state === "here";
  const [date, setDate] = useState<string>(today());
  const error = !isIsoDate(date)
    ? "Enter a date"
    : date > today()
      ? "This date is in the future"
      : run.releasedAt && date < dateOf(run.releasedAt)
        ? "This is before it was released"
        : isPeriodOpen(books.periods, date) ? undefined : "This date is in a closed period";
  const submit = (event: FormEvent) => {
    event.preventDefault();
    if (!error && isIsoDate(date)) send({ type: "confirm_file", runId: run.id, revision: run.revision, on: date });
  };
  return (
    <form noValidate onSubmit={submit} className="space-y-3">
      <p className="text-pretty text-muted">
        {run.payOn && run.payOn > today() ? `Upload it at your bank before ${longDate(run.payOn)}, and early enough for its cut-off time.` : "The day this file asks for has come. Your bank pays on the next one it can, or asks for a new file."} Then say so here, and its bills count as paid.
      </p>
      <Field label="Uploaded on" error={error}>
        {(control) => <input {...control} type="date" value={date} onChange={(event) => setDate(event.target.value)} />}
      </Field>
      <div className="flex flex-wrap justify-end gap-2">
        {cancel}
        <Button variant={isHere ? "secondary" : "primary"} disabled={state === "asking"} onClick={download}>Download file</Button>
        <Button type="submit" variant={isHere ? "primary" : "secondary"} disabled={Boolean(error)}>I uploaded it</Button>
      </div>
    </form>
  );
}

function Cancelling({ run, onBack }: { readonly run: PaymentRun; readonly onBack: () => void }) {
  const send = usePaymentCommands();
  const mayBeOut = run.status === "RELEASED" && run.way === "FILE";
  return (
    <div className="space-y-3">
      <p className={mayBeOut ? "text-pretty text-stop" : "text-pretty text-muted"}>
        {mayBeOut
          ? "If your bank has the file, it pays anyway, and these bills could be paid twice. Go on only if nobody uploaded it."
          : run.status === "RELEASED"
            ? "What was sent stays sent. The rest is called off and can be paid again. Money that moved to Plaid stays there for later payments."
            : "Nothing is sent, and its bills can be paid again."}
      </p>
      <div className="flex flex-wrap justify-end gap-2">
        <Button variant="ghost" onClick={onBack}>Back</Button>
        <Button variant="danger" onClick={() => send({ type: "cancel_payments", runId: run.id, revision: run.revision })}>{mayBeOut ? "Nobody uploaded it" : "Cancel this payment"}</Button>
      </div>
    </div>
  );
}
