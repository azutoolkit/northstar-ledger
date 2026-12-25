"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useMemo, useState } from "react";
import { today } from "@/data/clock";
import { type Bill, type Books, amountDue, vendorName } from "@/ledger/books";
import { type Cents, ZERO, cents, formatMoney, parseMoney, subtract, sumBy } from "@/ledger/money";
import { MOST_PAYMENTS, type Way, reservedIn } from "@/ledger/payment-runs";
import { payableAccount, vendorAccount } from "@/ledger/vendor-accounts";
import { type VendorCredit, creditLeft, openCredits } from "@/ledger/vendor-credits";
import { useCreditCommands } from "@/features/bills/use-credit-commands";
import { mostOf } from "@/features/bills/use-credit";
import { Section } from "@/features/shared/facts";
import { dueLabel, maskedAccount, plural } from "@/features/shared/format";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { readAmount } from "@/features/shared/payment-form";
import { Button } from "@/ui/button";
import { cx } from "@/ui/cx";
import { Segmented } from "@/ui/field";
import { DrawerLayout } from "@/ui/sheet";
import { PlaidNeed } from "./plaid-money";
import { usePaymentCommands } from "./use-payment-commands";
import { WAY_NAMES } from "./way-names";

/** Why a bill cannot be paid from here now, or null. */
function obstacle(books: Books, bill: Bill): string | null {
  const reserved = reservedIn(books, bill.id);
  if (reserved) return `In payment ${reserved.number}`;
  if (bill.billDate > today()) return "Dated in the future";
  if (payableAccount(books, bill.vendorId)) return null;
  return vendorAccount(books, bill.vendorId, "WAITING") ? "Bank details wait to be confirmed" : "No confirmed bank details";
}

interface PayBillsProps {
  readonly books: Books;
  /** Chosen from the start. */
  readonly first: string;
}

/** Chooses bills to pay together. Nothing leaves from here: the payment waits to be released. */
export function PayBills({ books, first }: PayBillsProps) {
  const router = useRouter();
  const send = usePaymentCommands();
  const [way, setWay] = useState<Way>(books.ways[0] ?? "FILE");
  const [ready, blocked] = useMemo(() => {
    const unpaid = books.bills.filter((bill) => amountDue(bill) > 0).toSorted((a, b) => a.dueDate.localeCompare(b.dueDate));
    const told = unpaid.map((bill) => ({ bill, why: obstacle(books, bill) }));
    return [told.filter(({ why }) => why === null).map(({ bill }) => bill), told.filter(({ why }) => why !== null)] as const;
  }, [books]);
  /** What was typed for each chosen bill. */
  const [chosen, setChosen] = useState<Readonly<Record<string, string>>>(() => {
    const bill = ready.find(({ id }) => id === first);
    return bill ? { [bill.id]: formatMoney(amountDue(bill)) } : {};
  });
  const payments = ready.flatMap((bill) => {
    const text = chosen[bill.id];
    return text === undefined ? [] : [{ bill, ...readAmount(text, amountDue(bill)) }];
  });
  const isRight = payments.length > 0 && payments.every(({ value }) => value !== null);
  const total = sumBy(payments, ({ value }) => value ?? ZERO);
  const vendors = new Set(payments.map(({ bill }) => bill.vendorId)).size;

  const toggle = (bill: Bill) =>
    setChosen(({ [bill.id]: before, ...rest }) => (before === undefined ? { ...rest, [bill.id]: formatMoney(amountDue(bill)) } : rest));
  const prepare = () => {
    const runId = crypto.randomUUID();
    const wanted = payments.flatMap(({ bill, value }) => (value ? [{ billId: bill.id, revision: bill.revision, amount: value }] : []));
    if (send({ type: "prepare_payments", runId, way, payments: wanted })) router.push(`/payments?payment=${runId}`);
  };

  const footer = (
    <div className="space-y-3">
      {books.ways.length > 1 && <Segmented label="How to pay" value={way} options={books.ways.map((value) => ({ value, label: WAY_NAMES[value] }))} onChange={setWay} />}
      <div className="flex items-center justify-between gap-4">
        <p aria-live="polite" className="text-pretty text-muted">
          {payments.length === 0 ? "Choose the bills to pay." : <><Money amount={total} className="font-medium text-ink" /> to {plural(vendors, "vendor", "vendors")}. Nothing leaves before it is released.</>}
        </p>
        <Button variant="primary" className="shrink-0" disabled={!isRight || payments.length > MOST_PAYMENTS} onClick={prepare}>Prepare payment</Button>
      </div>
      {way === "PLAID" && total > 0 && <PlaidNeed books={books} amount={total} />}
      {payments.length > MOST_PAYMENTS && <p className="text-stop">Pay at most {MOST_PAYMENTS} bills at once.</p>}
    </div>
  );

  if (books.ways.length === 0) {
    return (
      <DrawerLayout title="Pay bills">
        <p className="mt-2 text-pretty text-muted">To pay vendors from here, an owner sets up the bank file under Settings first. Until then, pay at your bank and record it on the bill.</p>
      </DrawerLayout>
    );
  }
  return (
    <DrawerLayout title="Pay bills" subtitle="The oldest due date first" footer={footer}>
      {ready.length === 0 ? (
        <p className="mt-2 text-pretty text-muted">No bill can be paid from here now.</p>
      ) : (
        <fieldset className="-mx-3">
          <legend className="sr-only">Bills to pay</legend>
          {ready.map((bill) => (
            <Payable key={bill.id} books={books} bill={bill} text={chosen[bill.id]} onToggle={() => toggle(bill)} onAmount={(text) => setChosen((all) => ({ ...all, [bill.id]: text }))}
              onLess={(due) => setChosen(({ [bill.id]: before, ...rest }) => (before === undefined || due === 0 ? rest : { ...rest, [bill.id]: formatMoney(cents(Math.min(parseMoney(before) ?? due, due))) }))} />
          ))}
        </fieldset>
      )}
      {blocked.length > 0 && (
        <Section title="Not from here yet">
          <ul className="space-y-3">
            {blocked.map(({ bill, why }) => (
              <li key={bill.id} className="flex items-baseline justify-between gap-4">
                <span className="min-w-0">
                  <Link href={`/bills?bill=${bill.id}`} replace className={linkStyle}>{vendorName(books, bill.vendorId)}</Link>
                  <span className="block text-muted">{why}</span>
                </span>
                <Money amount={amountDue(bill)} className="text-muted" />
              </li>
            ))}
          </ul>
        </Section>
      )}
    </DrawerLayout>
  );
}

interface PayableProps {
  readonly books: Books;
  readonly bill: Bill;
  /** Undefined when it is not chosen. */
  readonly text: string | undefined;
  readonly onToggle: () => void;
  readonly onAmount: (text: string) => void;
  /** Less is owed than before. */
  readonly onLess: (due: Cents) => void;
}

function Payable({ books, bill, text, onToggle, onAmount, onLess }: PayableProps) {
  const name = vendorName(books, bill.vendorId);
  const error = text === undefined ? undefined : readAmount(text, amountDue(bill)).error;
  const isLate = bill.dueDate < today();
  const { send } = useCreditCommands();
  const [credit] = openCredits(books, bill.vendorId);
  const takeOff = (one: VendorCredit) => {
    const amount = mostOf(one, bill);
    if (send({ type: "use_vendor_credit", creditId: one.id, revision: one.revision, billId: bill.id, amount })) onLess(subtract(amountDue(bill), amount));
  };
  return (
    <div className="rounded-lg px-3 py-2.5 transition hover:bg-hover">
      <div className="flex items-center gap-3">
        <label className="flex min-w-0 flex-1 cursor-pointer items-center gap-3 rounded-md has-focus-visible:outline-2 has-focus-visible:outline-accent">
          <input type="checkbox" checked={text !== undefined} onChange={onToggle} className="size-4 shrink-0 accent-accent outline-none" />
          <span className="min-w-0 flex-1">
            <span className="block truncate">{name}</span>
            <span className="block text-muted">Bill {bill.number}, <span className={cx(isLate && "text-stop")}>{dueLabel(bill.dueDate).replace(/^Due/, "due")}</span></span>
            <span className="block text-muted">To {maskedAccount(payableAccount(books, bill.vendorId)?.last4 ?? "")}</span>
          </span>
        </label>
        {text === undefined ? (
          <Money amount={amountDue(bill)} />
        ) : (
          <input
            aria-label={`Amount for bill ${bill.number}`} aria-invalid={Boolean(error)} inputMode="decimal" autoComplete="off" value={text} onChange={(event) => onAmount(event.target.value)}
            className="figures h-9 w-28 shrink-0 rounded-lg border border-line-strong bg-canvas px-3 text-right transition hover:border-muted aria-invalid:border-stop"
          />
        )}
      </div>
      {credit && (
        <div className="mt-2 ml-7 flex items-center justify-between gap-4">
          <span className="text-pretty text-muted">They owe you <Money amount={creditLeft(credit)} />, credit {credit.number}</span>
          <Button className="shrink-0" aria-label={`Use credit ${credit.number} on bill ${bill.number}`} onClick={() => takeOff(credit)}>Use credit</Button>
        </div>
      )}
      {error && <p role="alert" className="mt-1.5 text-right text-stop">{error}</p>}
    </div>
  );
}
