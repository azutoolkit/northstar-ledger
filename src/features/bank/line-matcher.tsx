"use client";

import Link from "next/link";
import { type ReactNode, useMemo } from "react";
import { useLedger } from "@/data/use-ledger";
import { AccountOptions } from "@/features/shared/account-options";
import { CustomerField } from "@/features/shared/customer-field";
import { directAccounts } from "@/ledger/accounts";
import { type BankLine, netOf, sideOf } from "@/ledger/bank";
import { type Books, findById, vendorName } from "@/ledger/books";
import { requestLabel } from "@/ledger/deposit-requests";
import { type Cents, formatMoney } from "@/ledger/money";
import { SERVICE_NAMES, payoutDetail } from "@/ledger/payouts";
import { type Action, useActions } from "@/features/command/actions";
import { EntryHistory } from "@/features/shared/entry-history";
import { dueLabel, shortDate } from "@/features/shared/format";
import { JournalPreview } from "@/features/shared/journal-preview";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { Button } from "@/ui/button";
import { Field, Segmented, Switch } from "@/ui/field";
import { DrawerLayout } from "@/ui/sheet";
import { lineEntries, lineSubtitle } from "./describe";
import { useBankCommands } from "./use-bank-commands";
import { type Kind, useMatchDraft } from "./use-match-draft";

interface LineMatcherProps {
  readonly books: Books;
  readonly line: BankLine;
  readonly onDone: () => void;
}

/** Explains one bank line: the suggestion is already filled in, and anything else is a tick away. */
export function LineMatcher({ books, line, onDone }: LineMatcherProps) {
  const draft = useMatchDraft(books, line);
  const { mayChange } = useLedger();
  const { send } = useBankCommands();
  const { command } = draft;

  const actions = useMemo<readonly Action[]>(
    () => (command && mayChange ? [{ id: "match-line", label: "Match this bank line", shortcut: "M", group: "Here", run: () => void (send(command) && onDone()) }] : []),
    [command, mayChange, send, onDone],
  );
  useActions(actions);

  const isIn = sideOf(line) === "in";
  const kinds: readonly { readonly value: Kind; readonly label: string }[] = [
    ...(draft.counterpart ? [{ value: "cancel", label: "Taken back" } as const] : []),
    { value: "clearing", label: isIn ? "Expected" : "On its way" },
    ...(draft.payouts.length > 0 ? [{ value: "payout", label: "Payouts" } as const] : []),
    ...(draft.returns.length > 0 ? [{ value: "returned", label: "Came back" } as const] : []),
    ...(draft.credits.length > 0 ? [{ value: "refunded", label: "Credits" } as const] : []),
    ...(draft.deposits.length > 0 ? [{ value: "paid_back", label: "Deposits" } as const] : []),
    { value: "documents", label: isIn ? "Invoices" : "Bills" },
    { value: "account", label: "Other" },
  ];
  const past = lineEntries(books, line);

  return (
    <DrawerLayout
      title={line.description}
      subtitle={lineSubtitle(line)}
      footer={mayChange && (
        <div className="flex items-center justify-between gap-4">
          <p aria-live="polite" className="text-pretty text-muted">{draft.problem ?? (command ? null : "Choose what this is.")}</p>
          <Button variant="primary" shortcut="M" disabled={!command} onClick={() => command && send(command) && onDone()}>
            Match
          </Button>
        </div>
      )}
    >
      <div className="mt-2 mb-6">
        <Money amount={line.amount} className="text-figure font-medium" />
        <p className="mt-1 text-pretty text-muted">{draft.reason ?? (line.takesBack ? "The bank took a line back, and this undoes it." : "Nothing in the books explains this yet.")}</p>
      </div>

      <Segmented label="What this is" value={draft.kind} options={kinds} onChange={draft.setKind} />
      <div className="mt-3">
        {draft.kind === "cancel" && draft.counterpart && <TakenBack line={line} other={draft.counterpart} />}
        {draft.kind === "clearing" && (
          <Choices label="Payments on their way" empty={isIn ? "No payment is on its way." : "No bill payment is on its way."}>
            {draft.items.map((item) => (
              <Choice
                key={item.id}
                title={item.name}
                detail={`${item.detail}, ${shortDate(item.on)}`}
                amount={netOf(item)}
                checked={draft.itemIds.includes(item.id)}
                onToggle={() => draft.toggleItem(item.id)}
              />
            ))}
          </Choices>
        )}
        {draft.kind === "payout" && (
          <Choices label="Payouts" empty="No payout is on its way.">
            {draft.payouts.map((payout) => (
              <Choice
                key={payout.id}
                only="payout"
                title={`${SERVICE_NAMES[payout.service]} payout`}
                detail={`${payoutDetail(books, payout)}, ${shortDate(payout.on)}`}
                amount={payout.amount}
                checked={draft.payoutId === payout.id}
                onToggle={() => draft.setPayoutId(payout.id)}
              />
            ))}
          </Choices>
        )}
        {draft.kind === "returned" && (
          <Choices label="Payments that may have come back" empty="No payment of this amount was made.">
            {draft.returns.map((payment) => {
              const bill = findById(books.bills, payment.billId);
              return (
                <Choice
                  key={payment.id}
                  only="returned"
                  title={vendorName(books, bill?.vendorId ?? "")}
                  detail={`Bill ${bill?.number ?? ""}, paid ${shortDate(payment.on)}`}
                  amount={payment.amount}
                  checked={draft.returnedId === payment.id}
                  onToggle={() => draft.setReturnedId(payment.id)}
                />
              );
            })}
          </Choices>
        )}
        {draft.kind === "documents" && (
          <Choices label={isIn ? "Open invoices" : "Unpaid bills"} empty={isIn ? "Nobody owed anything on this date." : "Nothing was owed on this date."}>
            {draft.documents.map(({ id, party, number, due, dueDate }) => {
              const paid = draft.allocations.find((allocation) => allocation.document.id === id)?.amount;
              return (
                <Choice
                  key={id}
                  title={party}
                  detail={`${isIn ? "Invoice" : "Bill"} ${number}, ${paid !== undefined && paid < due ? `pays ${formatMoney(paid)} of it` : dueLabel(dueDate).replace(/^Due/, "due")}`}
                  amount={due}
                  checked={draft.documentIds.includes(id)}
                  onToggle={() => draft.toggleDocument(id)}
                />
              );
            })}
          </Choices>
        )}
        {draft.kind === "documents" && draft.rest > 0 && (
          <div className="mt-4 space-y-3 px-3">
            <CustomerField
              label={`Keep ${draft.rest === line.amount ? "all of it" : `the other ${formatMoney(draft.rest)}`} as a deposit of`}
              none="Nobody" customers={books.customers} value={draft.depositor} onChange={draft.setDepositor}
            />
            {draft.requests.length > 0 && (
              <Field label="Pays">
                {(control) => (
                  <select {...control} value={draft.requestId} onChange={(event) => draft.setRequestId(event.target.value)}>
                    {draft.requests.map((request) => <option key={request.id} value={request.id}>{requestLabel(request)}, {request.description}</option>)}
                    <option value="">No request</option>
                  </select>
                )}
              </Field>
            )}
          </div>
        )}
        {draft.kind === "paid_back" && (
          <Choices label="Deposits of customers" empty="No customer had a deposit on this date.">
            {draft.deposits.map(({ id, party, due, on }) => {
              const paid = draft.paidBack.find((refund) => refund.document.id === id)?.amount;
              return (
                <Choice
                  key={id}
                  title={party}
                  detail={`Deposit of ${shortDate(on)}${paid !== undefined && paid < due ? `, pays back ${formatMoney(paid)} of it` : ""}`}
                  amount={due}
                  checked={draft.depositIds.includes(id)}
                  onToggle={() => draft.toggleDeposit(id)}
                />
              );
            })}
          </Choices>
        )}
        {draft.kind === "refunded" && (
          <Choices label="Credits of vendors" empty="No vendor owed anything on this date.">
            {draft.credits.map(({ id, party, number, due, on }) => {
              const paid = draft.refunds.find((refund) => refund.document.id === id)?.amount;
              return (
                <Choice
                  key={id}
                  title={party}
                  detail={`Credit ${number}, ${paid !== undefined && paid < due ? `pays out ${formatMoney(paid)} of it` : shortDate(on)}`}
                  amount={due}
                  checked={draft.creditIds.includes(id)}
                  onToggle={() => draft.toggleCredit(id)}
                />
              );
            })}
          </Choices>
        )}
        {draft.kind === "account" && (
          <Field label="Account">
            {(control) => (
              <select {...control} value={draft.account} onChange={(event) => draft.chooseAccount(event.target.value)}>
                <option value="">Choose an account</option>
                <AccountOptions accounts={directAccounts(books.accounts)} all={books.accounts} chosen={draft.account} />
              </select>
            )}
          </Field>
        )}
        {draft.fee !== null && (
          <Switch
            className="mt-2 px-3"
            label={`Accept ${formatMoney(draft.fee)} as a fee`}
            checked={draft.acceptFee}
            onChange={(event) => draft.setAcceptFee(event.target.checked)}
          />
        )}
      </div>

      {draft.lines.length > 0 && (
        <div className="mt-7">
          <JournalPreview caption="What this will post" lines={draft.lines} />
          {draft.entryCount > 1 && (
            <p className="mt-3 text-pretty text-muted">
              Posted as {draft.entryCount} entries: {draft.entryCount === 2 ? "the payment" : `a payment for each ${isIn ? "invoice" : "bill"}`}, then {isIn ? "the money at the bank" : "the bank line"}.
            </p>
          )}
        </div>
      )}
      {past.length > 0 && <EntryHistory books={books} entries={past} />}
    </DrawerLayout>
  );
}

/** The two lines that undo each other, and what stands in the way. */
function TakenBack({ line, other }: { readonly line: BankLine; readonly other: BankLine }) {
  return (
    <div className="px-3 py-2.5">
      <Link href={`/bank?line=${other.id}`} className={linkStyle}>{other.description}</Link>
      <p className="text-muted">{lineSubtitle(other)}</p>
      <p className="mt-3 max-w-prose text-pretty">
        {!other.match
          ? "Together they are nothing, so nothing is posted."
          : line.takesBack
            ? "That line is matched. If the bank was right to take it back, undo its match first, and what it paid is open again."
            : "That line is explained on its own."}
      </p>
    </div>
  );
}

function Choices({ label, empty, children }: { readonly label: string; readonly empty: string; readonly children: readonly ReactNode[] }) {
  if (children.length === 0) return <p className="px-3 py-4 text-muted">{empty}</p>;
  return (
    <fieldset>
      <legend className="sr-only">{label}</legend>
      {children}
    </fieldset>
  );
}

interface ChoiceProps {
  readonly title: string;
  readonly detail: string;
  readonly amount: Cents;
  readonly checked: boolean;
  readonly onToggle: () => void;
  /** The name of the group, when only one of it can be chosen. */
  readonly only?: string;
}

function Choice({ title, detail, amount, checked, onToggle, only }: ChoiceProps) {
  return (
    <label className="flex cursor-pointer items-center gap-3 rounded-lg px-3 py-2.5 transition hover:bg-hover has-focus-visible:outline-2 has-focus-visible:-outline-offset-2 has-focus-visible:outline-accent">
      <input type={only ? "radio" : "checkbox"} name={only} checked={checked} onChange={onToggle} className="size-4 shrink-0 accent-accent outline-none" />
      <span className="min-w-0 flex-1">
        <span className="block truncate">{title}</span>
        <span className="block text-muted">{detail}</span>
      </span>
      <Money amount={amount} />
    </label>
  );
}
