"use client";

import Link from "next/link";
import { useCallback, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import { DepositLink, RequestLink } from "@/features/deposits/deposit-link";
import { AccountOptions } from "@/features/shared/account-options";
import { CustomerField } from "@/features/shared/customer-field";
import { type AccountCode, accountName, directAccounts, findAccount } from "@/ledger/accounts";
import { type Books, customerName, findById } from "@/ledger/books";
import type { MovementCommand } from "@/ledger/deciding";
import { invoiceNumber } from "@/ledger/invoices";
import { type Cents, cents, formatMoney } from "@/ledger/money";
import { type Movement, SERVICE_NAMES, isUndecided, movementLabel } from "@/ledger/payouts";
import { EntryHistory } from "@/features/shared/entry-history";
import { Facts } from "@/features/shared/facts";
import { longDate } from "@/features/shared/format";
import { JournalPreview } from "@/features/shared/journal-preview";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { Button } from "@/ui/button";
import { Field, Segmented } from "@/ui/field";
import { DrawerLayout } from "@/ui/sheet";
import { useToasts } from "@/ui/toast";
import { movementStory } from "./describe";

type Kind = "return" | "deposit" | "account";

const KINDS = [
  { value: "return", label: "A return" },
  { value: "deposit", label: "A deposit" },
  { value: "account", label: "Something else" },
] as const satisfies readonly { value: Kind; label: string }[];

/** Says what was done, with a way back. Answers whether it went through. */
function useMovementCommands() {
  const { run } = useLedger();
  const { show } = useToasts();
  return useCallback(
    function send(command: MovementCommand): boolean {
      const result = run(command);
      if (!result.ok) {
        show({ text: result.error.message, tone: "problem" });
        return false;
      }
      if (result.value.kind !== "movement") return true;
      const { did, movement } = result.value;
      const amount = formatMoney(cents(Math.abs(movement.amount)));
      if (did === "reopen_movement") {
        show({ text: `Taken back. ${amount} needs an explanation again.` });
        return true;
      }
      show({
        text: `Posted ${amount}`,
        action: { label: "Undo", shortcut: "Z", run: () => void send({ type: "reopen_movement", movementId: movement.id, revision: movement.revision }) },
      });
      return true;
    },
    [run, show],
  );
}

function postedAs(books: Books, amount: Cents, to: NonNullable<Movement["posted"]>["to"]): string {
  if (to === "return") return "A return, with its sales tax";
  if (to === "deposit") return amount < 0 ? "A deposit that went back" : "A deposit";
  return accountName(books.accounts, to);
}

interface MovementDetailsProps {
  readonly books: Books;
  readonly movement: Movement;
  readonly onDone: () => void;
}

/** Money that moved at a service. Only a person knows what it was, so nothing is posted before they say so. */
export function MovementDetails({ books, movement, onDone }: MovementDetailsProps) {
  const { mayChange, preview } = useLedger();
  const send = useMovementCommands();
  const { id, revision, service, posted, payoutId, bankLineId } = movement;
  const invoice = movement.invoiceId === undefined ? undefined : findById(books.invoices, movement.invoiceId);
  const mayBeReturn = invoice !== undefined && movement.amount < 0;
  const deposit = movement.depositId === undefined ? undefined : findById(books.deposits, movement.depositId);
  const request = movement.requestId === undefined ? undefined : findById(books.depositRequests, movement.requestId);
  const mayBe: Record<Kind, boolean> = { return: mayBeReturn, deposit: movement.amount > 0 || movement.depositId !== undefined, account: true };
  const [kind, setKind] = useState<Kind>(mayBe.deposit && (movement.depositId ?? movement.requestId) !== undefined ? "deposit" : mayBeReturn ? "return" : "account");
  const [customerId, setCustomerId] = useState(request?.customerId ?? "");
  const [account, setAccount] = useState<AccountCode | "">("");

  const how = {
    return: { kind: "return" } as const,
    deposit: movement.amount < 0 ? ({ kind: "deposit" } as const) : customerId === "" ? null : ({ kind: "deposit", customerId } as const),
    account: account === "" ? null : ({ kind: "account", account } as const),
  }[kind];
  const command: MovementCommand | null = how && isUndecided(movement) ? { type: "post_movement", movementId: id, revision, how } : null;
  const result = command && preview(command);
  const lines = result?.ok && result.value.kind === "movement" ? result.value.entry.lines : null;
  const entries = books.journal.filter(({ source }) => source.id === id);

  const footer = posted ? (
    <>
      <p className="text-pretty text-muted">{bankLineId ? "It has reached the bank. Undo that match first." : "Taking it back posts the opposite entry."}</p>
      <Button disabled={bankLineId !== undefined} onClick={() => send({ type: "reopen_movement", movementId: id, revision })}>Take back</Button>
    </>
  ) : (
    <>
      <p aria-live="polite" className="text-pretty text-muted">{result && !result.ok ? result.error.message : command ? null : "Choose what this was."}</p>
      <Button variant="primary" disabled={!result?.ok} onClick={() => command && send(command) && onDone()}>Post</Button>
    </>
  );

  return (
    <DrawerLayout
      title={movementLabel(books, movement)}
      subtitle={longDate(movement.on)}
      footer={mayChange && (posted || isUndecided(movement)) && <div className="flex items-center justify-between gap-4">{footer}</div>}
    >
      <div className="mt-2 mb-6">
        <Money amount={movement.amount} className="text-figure font-medium" />
        <p className="mt-1 text-pretty text-muted">{movementStory(movement)}</p>
      </div>
      <div className="mb-7">
        <Facts
          items={[
            ...(invoice ? ([["Invoice", <Link key="invoice" href={`/invoices?invoice=${invoice.id}`} className={linkStyle}>{customerName(books, invoice.customerId)}, {invoiceNumber(invoice)}</Link>]] as const) : []),
            ...(request ? ([["Asked for", <RequestLink key="request" request={request} />]] as const) : []),
            ...(movement.fee !== 0 ? ([[movement.fee > 0 ? "Fee" : "Fee given back", <Money key="fee" amount={cents(Math.abs(movement.fee))} />]] as const) : []),
            ["Payout", payoutId ? <Link key="payout" href={`/bank?payout=${payoutId}`} className={linkStyle}>{SERVICE_NAMES[service]} payout</Link> : "Not sent yet"],
            ...(deposit ? ([[movement.amount < 0 ? "Gives back" : "Deposit", <DepositLink key="deposit" deposit={deposit}>Deposit of {customerName(books, deposit.customerId)}</DepositLink>]] as const) : []),
            ...(posted ? ([["Posted as", postedAs(books, movement.amount, posted.to)]] as const) : []),
          ]}
        />
      </div>
      {isUndecided(movement) && (
        <>
          {(mayBe.return || mayBe.deposit) && <Segmented label="What this was" value={kind} options={KINDS.filter(({ value }) => mayBe[value])} onChange={setKind} />}
          {kind === "deposit" && movement.amount > 0 && (
            <div className="mt-3">
              <CustomerField label="Whose deposit" none="Choose a customer" customers={books.customers} value={customerId} onChange={setCustomerId} />
            </div>
          )}
          {kind === "account" && (
            <div className="mt-3">
              <Field label="Account">
                {(control) => (
                  <select {...control} value={account} onChange={(event) => setAccount(findAccount(books.accounts, event.target.value)?.code ?? "")}>
                    <option value="">Choose an account</option>
                    <AccountOptions accounts={directAccounts(books.accounts)} />
                  </select>
                )}
              </Field>
            </div>
          )}
        </>
      )}
      {lines && (
        <div className="mt-7">
          <JournalPreview caption="What this will post" lines={lines} />
        </div>
      )}
      {entries.length > 0 && <EntryHistory books={books} entries={entries} />}
    </DrawerLayout>
  );
}
