"use client";

import Link from "next/link";
import { useCallback, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import { ACCOUNTS, type AccountCode, accountOf } from "@/ledger/accounts";
import { DIRECT_ACCOUNTS } from "@/ledger/bank";
import { type Books, customerName, findById } from "@/ledger/books";
import type { MovementCommand } from "@/ledger/deciding";
import { invoiceNumber } from "@/ledger/invoices";
import { cents, formatMoney } from "@/ledger/money";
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

const KINDS = [
  { value: "return", label: "A return" },
  { value: "account", label: "Something else" },
] as const;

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
  const [kind, setKind] = useState<"return" | "account">(mayBeReturn ? "return" : "account");
  const [account, setAccount] = useState<AccountCode | "">("");

  const how = kind === "return" ? ({ kind } as const) : account === "" ? null : ({ kind, account } as const);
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
            ...(movement.fee !== 0 ? ([[movement.fee > 0 ? "Fee" : "Fee given back", <Money key="fee" amount={cents(Math.abs(movement.fee))} />]] as const) : []),
            ["Payout", payoutId ? <Link key="payout" href={`/bank?payout=${payoutId}`} className={linkStyle}>{SERVICE_NAMES[service]} payout</Link> : "Not sent yet"],
            ...(posted ? ([["Posted as", posted.to === "return" ? "A return, with its sales tax" : accountOf(posted.to).name]] as const) : []),
          ]}
        />
      </div>
      {isUndecided(movement) && (
        <>
          {mayBeReturn && <Segmented label="What this was" value={kind} options={KINDS} onChange={setKind} />}
          {kind === "account" && (
            <div className="mt-3">
              <Field label="Account">
                {(control) => (
                  <select {...control} value={account} onChange={(event) => setAccount(ACCOUNTS.find(({ code }) => code === event.target.value)?.code ?? "")}>
                    <option value="">Choose an account</option>
                    {DIRECT_ACCOUNTS.map(({ code, name }) => (
                      <option key={code} value={code}>{code} {name}</option>
                    ))}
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
