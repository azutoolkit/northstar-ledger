"use client";

import { type FormEvent, useState } from "react";
import { today } from "@/data/clock";
import { useLedger } from "@/data/use-ledger";
import { AccountOptions } from "@/features/shared/account-options";
import { billableAccounts, findAccount, isAccountCode } from "@/ledger/accounts";
import type { Books } from "@/ledger/books";
import { isIsoDate } from "@/ledger/calendar";
import { ZERO, parseMoney } from "@/ledger/money";
import { creditsLikeTyped, recentBills } from "@/ledger/policy";
import { creditLines } from "@/ledger/splitting";
import type { VendorCreditCommand } from "@/ledger/vendor-credits";
import { JournalPreview } from "@/features/shared/journal-preview";
import { AmountField } from "@/features/shared/payment-form";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { DrawerLayout } from "@/ui/sheet";
import { useCreditCommands } from "./use-credit-commands";

interface NewCreditProps {
  readonly books: Books;
  readonly vendorId?: string;
  readonly onDone: (creditId: string) => void;
}

/** What a vendor owes back, for when there is no paper to upload. */
export function NewCredit({ books, vendorId: startWith = "", onDone }: NewCreditProps) {
  const { preview } = useLedger();
  const { send } = useCreditCommands();
  const billable = billableAccounts(books.accounts);
  /** An account is suggested from the last bill, and stays once it was chosen. */
  const usual = (id: string): string => {
    const last = recentBills(books, id)[0]?.account;
    return last && findAccount(billable, last) ? last : "";
  };
  const [account, setAccount] = useState(() => usual(startWith));
  const [creditId] = useState(() => `vc-${crypto.randomUUID()}`);
  const [vendorId, setVendorId] = useState(startWith);
  const [number, setNumber] = useState("");
  const [on, setOn] = useState<string>(today());
  const [amountText, setAmountText] = useState("");
  const [reason, setReason] = useState("");
  const [wasSent, setWasSent] = useState(false);

  const amount = parseMoney(amountText);
  const command: VendorCreditCommand | null =
    vendorId && isIsoDate(on) && isAccountCode(account) ? { type: "record_vendor_credit", creditId, vendorId, number, on, amount: amount ?? ZERO, account, reason } : null;
  const result = command && preview(command);
  const problem = !command ? "Choose the vendor, the date and the account." : result && !result.ok ? result.error.message : null;

  const [similar] = creditsLikeTyped(books, vendorId, { number, amount: amount ?? ZERO, billDate: on });

  const chooseVendor = (id: string) => {
    setVendorId(id);
    if (account === "") setAccount(usual(id));
  };
  const submit = (event: FormEvent) => {
    event.preventDefault();
    setWasSent(true);
    if (command && !problem && send(command)) onDone(creditId);
  };

  return (
    <DrawerLayout title="Add a credit" subtitle="What a vendor owes you back">
      <form noValidate onSubmit={submit} className="mt-2 grid grid-cols-2 gap-x-3 gap-y-4">
        <div className="col-span-2">
          <Field label="Vendor">
            {(control) => (
              <select {...control} autoFocus value={vendorId} onChange={(event) => chooseVendor(event.target.value)}>
                <option value="">Choose a vendor</option>
                {books.vendors.toSorted((a, b) => a.name.localeCompare(b.name)).map(({ id, name }) => <option key={id} value={id}>{name}</option>)}
              </select>
            )}
          </Field>
        </div>
        <Field label="Credit number">{(control) => <input {...control} autoComplete="off" maxLength={60} value={number} onChange={(event) => setNumber(event.target.value)} />}</Field>
        <Field label="Dated">{(control) => <input {...control} type="date" value={on} onChange={(event) => setOn(event.target.value)} />}</Field>
        <AmountField isFirst={false} amountText={amountText} amountError={wasSent && !amount ? "Enter an amount like 1,250.00" : undefined} onAmount={setAmountText} />
        <Field label="Account">
          {(control) => (
            <select {...control} value={account} onChange={(event) => setAccount(event.target.value)}>
              <option value="">Choose an account</option>
              <AccountOptions accounts={billable} />
            </select>
          )}
        </Field>
        <div className="col-span-2">
          <Field label="Reason">{(control) => <input {...control} autoComplete="off" maxLength={200} placeholder="Two cartons went back" value={reason} onChange={(event) => setReason(event.target.value)} />}</Field>
        </div>
        <p role="status" className="col-span-2 text-pretty empty:hidden">
          {similar && `Credit ${similar} of this vendor looks like the same one. Add this only if it is another.`}
        </p>
        <p role="alert" className="col-span-2 text-pretty text-stop empty:hidden">{wasSent && amount ? problem : null}</p>
        <div className="col-span-2 flex justify-end"><Button type="submit" variant="primary">Add credit</Button></div>
      </form>
      {amount && isAccountCode(account) && (
        <div className="mt-7"><JournalPreview caption="Journal entry this will post" lines={creditLines({ amount, account })} /></div>
      )}
      <p className="mt-6 text-pretty text-muted">If you have the credit as a file, add it in the queue instead. The file then stays with it.</p>
    </DrawerLayout>
  );
}
