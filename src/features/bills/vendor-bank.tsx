"use client";

import { type FormEvent, useState } from "react";
import { useSession } from "@/data/session";
import { type Asking, useWork } from "@/data/use-work";
import { mediumDate } from "@/features/shared/format";
import { Section } from "@/features/shared/facts";
import { type AccountKind, isAccountNumber, isRoutingNumber } from "@/ledger/bank-file";
import { type Books, type Vendor, mayApprove, personName } from "@/ledger/books";
import { dateOf } from "@/ledger/calendar";
import { type VendorAccount, type VendorDetails, isAgainstBills, vendorAccount } from "@/ledger/vendor-accounts";
import { Button } from "@/ui/button";
import { Field, Segmented } from "@/ui/field";
import { useToasts } from "@/ui/toast";

const digits = (text: string): string => text.replace(/[\s-]/g, "");
const kindName = (kind: AccountKind): string => (kind === "CHECKING" ? "Checking" : "Savings");

interface VendorBankProps {
  readonly books: Books;
  readonly vendor: Vendor;
  /** What it stands in: a section of a drawer, or a group of a page. */
  readonly frame?: typeof Section;
}

/** Where a vendor is paid. Whoever enters it is not who confirms it, because a false account is how bills are stolen. */
export function VendorBank({ books, vendor, frame: Frame = Section }: VendorBankProps) {
  const work = useWork();
  const { actor } = useSession();
  const { show } = useToasts();
  const [doing, setDoing] = useState<"entering" | "confirming" | null>(null);
  const [isBusy, setBusy] = useState(false);
  const paid = vendorAccount(books, vendor.id, "CONFIRMED");
  const waiting = vendorAccount(books, vendor.id, "WAITING");

  const ask = async (asking: Asking<void>, done: string) => {
    if (!work) return;
    setBusy(true);
    const result = await work.ask(asking);
    setBusy(false);
    show(result.ok ? { text: done } : { text: result.error.message, tone: "problem" });
    if (result.ok) setDoing(null);
  };
  const remove = (account: VendorAccount) =>
    void ask((client, by) => client.removeAccount({ ...by, vendorId: vendor.id, accountId: account.id }), `${vendor.name} is not paid at the account ending in ${account.last4} any more`);
  const mustBeSomebodyElse = waiting?.enteredBy === actor.id && books.people.filter(mayApprove).length > 1;

  return (
    <Frame title="Bank details">
      <div className="space-y-5">
        {paid && (
          <div>
            <AccountLines account={paid} note={paid.confirmedBy ? `Confirmed by ${personName(books, paid.confirmedBy)}${paid.confirmedAt ? ` on ${mediumDate(dateOf(paid.confirmedAt))}` : ""}` : ""} />
            {isAgainstBills(vendor, paid) && (
              <p className="mt-2 text-pretty text-stop">The approved bills name an account ending in {vendor.bankLast4}. Enter that one before paying from here.</p>
            )}
          </div>
        )}
        {waiting && doing === null && (
          <div>
            <AccountLines account={waiting} note={`${paid ? "New, and " : ""}not confirmed. Entered by ${personName(books, waiting.enteredBy)}`} />
            {mustBeSomebodyElse && <p className="mt-2 text-pretty text-muted">Somebody else has to call {vendor.name} and confirm it.</p>}
          </div>
        )}
        {!paid && !waiting && doing === null && (
          <p className="text-pretty text-muted">{work ? `Enter where ${vendor.name} is paid, to pay it from here.` : `Nobody has entered where ${vendor.name} is paid.`}</p>
        )}
        {doing === "entering" && (
          <EnterForm
            vendor={vendor} busy={isBusy} onCancel={() => setDoing(null)}
            onSend={(details) => void ask((client, by) => client.enterAccount({ ...by, vendorId: vendor.id, details }), `Bank details of ${vendor.name} entered. They wait to be confirmed.`)}
          />
        )}
        {doing === "confirming" && waiting && (
          <ConfirmForm
            vendor={vendor} account={waiting} busy={isBusy} onCancel={() => setDoing(null)}
            onSend={(numbers) =>
              void ask((client, by) => client.confirmAccount({ ...by, vendorId: vendor.id, accountId: waiting.id, ...numbers }), `${vendor.name} can be paid at the account ending in ${waiting.last4}`)
            }
          />
        )}
        {work && doing === null && (
          <div className="flex flex-wrap gap-2">
            {waiting && !mustBeSomebodyElse && <Button onClick={() => setDoing("confirming")}>Confirm bank details</Button>}
            {waiting ? (
              <Button variant="ghost" disabled={isBusy} onClick={() => remove(waiting)}>Discard</Button>
            ) : (
              <Button onClick={() => setDoing("entering")}>{paid ? "Change bank details" : "Enter bank details"}</Button>
            )}
            {paid && !waiting && <Button variant="ghost" disabled={isBusy} onClick={() => remove(paid)}>Remove</Button>}
          </div>
        )}
      </div>
    </Frame>
  );
}

function AccountLines({ account: { holder, kind, last4, business }, note }: { readonly account: VendorAccount; readonly note: string }) {
  return (
    <>
      <p>{holder}</p>
      <p className="mt-0.5">{kindName(kind)}{business ? "" : ", of a person"}, ending in <span className="figures">{last4}</span></p>
      <p className="mt-0.5 text-muted">{note}</p>
    </>
  );
}

interface EnterFormProps {
  readonly vendor: Vendor;
  readonly busy: boolean;
  readonly onCancel: () => void;
  readonly onSend: (details: VendorDetails) => void;
}

function EnterForm({ vendor, busy, onCancel, onSend }: EnterFormProps) {
  const [holder, setHolder] = useState(vendor.name);
  const [routing, setRouting] = useState("");
  const [number, setNumber] = useState("");
  const [kind, setKind] = useState<AccountKind>("CHECKING");
  const [whose, setWhose] = useState<"business" | "person">("business");
  const [isChecked, setChecked] = useState(false);
  const errors = {
    holder: holder.trim() ? undefined : "Enter the name on the account",
    routing: isRoutingNumber(digits(routing)) ? undefined : "This is not the routing number of a bank",
    number: !isAccountNumber(digits(number))
      ? "An account number has 4 to 17 digits"
      : isAgainstBills(vendor, { last4: digits(number).slice(-4) })
        ? `The approved bills name an account ending in ${vendor.bankLast4}`
        : undefined,
  };
  const submit = (event: FormEvent) => {
    event.preventDefault();
    setChecked(true);
    if (errors.holder || errors.routing || errors.number) return;
    onSend({ holder: holder.trim(), routing: digits(routing), number: digits(number), kind, business: whose === "business" });
  };
  return (
    <form noValidate onSubmit={submit} className="space-y-4">
      <Field label="Name on the account" error={isChecked ? errors.holder : undefined}>
        {(control) => <input {...control} autoFocus autoComplete="off" maxLength={100} value={holder} onChange={(event) => setHolder(event.target.value)} />}
      </Field>
      <div className="grid gap-x-3 gap-y-4 sm:grid-cols-2">
        <Field label="Routing number" error={isChecked ? errors.routing : undefined}>
          {({ className, ...control }) => (
            <input {...control} inputMode="numeric" autoComplete="off" maxLength={12} value={routing} onChange={(event) => setRouting(event.target.value)} className={`${className} figures`} />
          )}
        </Field>
        <Field label="Account number" error={isChecked ? errors.number : undefined}>
          {({ className, ...control }) => (
            <input {...control} inputMode="numeric" autoComplete="off" maxLength={24} value={number} onChange={(event) => setNumber(event.target.value)} className={`${className} figures`} />
          )}
        </Field>
      </div>
      <Segmented label="Kind of account" value={kind} options={[{ value: "CHECKING", label: "Checking" }, { value: "SAVINGS", label: "Savings" }]} onChange={setKind} />
      <Segmented label="Whose account" value={whose} options={[{ value: "business", label: "A business" }, { value: "person", label: "A person" }]} onChange={setWhose} />
      <p className="text-pretty text-muted">The numbers are stored encrypted. Afterwards only the last four digits are shown.</p>
      <div className="flex justify-end gap-2">
        <Button variant="ghost" onClick={onCancel}>Cancel</Button>
        <Button type="submit" variant="primary" disabled={busy}>Save bank details</Button>
      </div>
    </form>
  );
}

interface ConfirmFormProps {
  readonly vendor: Vendor;
  readonly account: VendorAccount;
  readonly busy: boolean;
  readonly onCancel: () => void;
  readonly onSend: (numbers: { readonly routing: string; readonly number: string }) => void;
}

function ConfirmForm({ vendor, account, busy, onCancel, onSend }: ConfirmFormProps) {
  const [routing, setRouting] = useState("");
  const [number, setNumber] = useState("");
  const submit = (event: FormEvent) => {
    event.preventDefault();
    onSend({ routing: digits(routing), number: digits(number) });
  };
  return (
    <form noValidate onSubmit={submit} className="space-y-4">
      <p className="text-pretty">
        Call {vendor.name} on a number you know already, not one from the bill or from a mail. Ask for the routing number and the account number, and enter what they say. The account should end in{" "}
        <span className="figures">{account.last4}</span>.
      </p>
      <Field label="Routing number, as the vendor said it">
        {({ className, ...control }) => (
          <input {...control} autoFocus inputMode="numeric" autoComplete="off" maxLength={12} value={routing} onChange={(event) => setRouting(event.target.value)} className={`${className} figures`} />
        )}
      </Field>
      <Field label="Account number, as the vendor said it">
        {({ className, ...control }) => (
          <input {...control} inputMode="numeric" autoComplete="off" maxLength={40} value={number} onChange={(event) => setNumber(event.target.value)} className={`${className} figures`} />
        )}
      </Field>
      <div className="flex justify-end gap-2">
        <Button variant="ghost" onClick={onCancel}>Cancel</Button>
        <Button type="submit" variant="primary" disabled={busy || !isRoutingNumber(digits(routing)) || !isAccountNumber(digits(number))}>Confirm</Button>
      </div>
    </form>
  );
}
