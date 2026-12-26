"use client";

import Link from "next/link";
import { useLedger } from "@/data/use-ledger";
import { accountName } from "@/ledger/accounts";
import { type BankLine, clearingItems, counterpartOf, itemLabel } from "@/ledger/bank";
import { type Books, customerName, findById, personName, vendorName } from "@/ledger/books";
import { SERVICE_NAMES, payoutDetail } from "@/ledger/payouts";
import { DepositLink } from "@/features/deposits/deposit-link";
import { EntryHistory } from "@/features/shared/entry-history";
import { Facts } from "@/features/shared/facts";
import { dateTime } from "@/features/shared/format";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { Button } from "@/ui/button";
import { DrawerLayout } from "@/ui/sheet";
import { lineEntries, lineSubtitle } from "./describe";
import { PayoutContents } from "./payout-details";
import { useBankCommands } from "./use-bank-commands";

interface MatchedLineProps {
  readonly books: Books;
  readonly line: BankLine;
  readonly match: NonNullable<BankLine["match"]>;
}

export function MatchedLine({ books, line, match }: MatchedLineProps) {
  const { mayChange } = useLedger();
  const { send } = useBankCommands();
  const settled = clearingItems(books).filter((item) => item.bankLineId === line.id);
  const payout = books.payouts.find((candidate) => candidate.bankLineId === line.id);
  const returned = books.billPayments.find(({ returnedLineId }) => returnedLineId === line.id);
  const refunds = match.how.kind === "refunded" ? match.how.allocations : [];
  const kept = books.deposits.find((deposit) => deposit.lineId === line.id && !deposit.voided);
  const paidBack = match.how.kind === "paid_back" ? match.how.allocations.flatMap(({ depositId }) => findById(books.deposits, depositId) ?? []) : [];
  const cancelled = match.how.kind === "cancel";
  const other = match.how.kind === "cancel" ? findById(books.bankLines, match.how.lineId) : counterpartOf(books, line);
  return (
    <DrawerLayout
      title={line.description}
      subtitle={lineSubtitle(line)}
      footer={mayChange && (
        <div className="flex items-center justify-between gap-4">
          <p className="text-pretty text-muted">{cancelled ? "Undoing opens both lines again." : "Undoing posts the opposite entries."}</p>
          <Button onClick={() => send({ type: "unmatch_bank_line", lineId: line.id, revision: line.revision })}>Undo match</Button>
        </div>
      )}
    >
      <div className="mt-2 mb-6">
        <Money amount={line.amount} className="text-figure font-medium" />
        <p className="mt-1 text-muted">Matched</p>
      </div>
      <Facts
        items={[
          ...(payout ? [[`${SERVICE_NAMES[payout.service]} payout`, payoutDetail(books, payout)] as const] : []),
          ...(other ? [[line.takesBack ? "Takes back" : other.takesBack === line.id ? "Taken back by" : "Cancelled out by", <Link key="other" href={`/bank?line=${other.id}`} className={linkStyle}>{other.description}</Link>] as const] : []),
          ...(returned ? [["Came back", <Link key="returned" href={`/bills?bill=${returned.billId}`} className={linkStyle}>{`Payment to ${vendorName(books, findById(books.bills, returned.billId)?.vendorId ?? "")}`}</Link>] as const] : []),
          ...refunds.map(({ creditId }) => {
            const credit = findById(books.vendorCredits, creditId);
            return ["Pays out", <Link key={creditId} href={`/bills?credit=${creditId}`} className={linkStyle}>{credit ? `Credit ${credit.number} of ${vendorName(books, credit.vendorId)}` : "A credit"}</Link>] as const;
          }),
          ...(kept ? [["Deposit", <DepositLink key="kept" deposit={kept}><Money amount={kept.amount} /> of {customerName(books, kept.customerId)}</DepositLink>] as const] : []),
          ...(paidBack.length > 0 ? [["Pays back", <ul key="paid-back" className="space-y-1">{paidBack.map((deposit) => <li key={deposit.id}><DepositLink deposit={deposit}>Deposit of {customerName(books, deposit.customerId)}</DepositLink></li>)}</ul>] as const] : []),
          ...(payout || cancelled || returned || refunds.length + paidBack.length > 0 || (kept && settled.length === 0) ? [] : [match.how.kind === "account"
            ? ["Account", accountName(books.accounts, match.how.account)] as const
            : [
                "Explained by",
                <ul key="items" className="space-y-1">
                  {settled.map((item) => (
                    <li key={item.id}>
                      <Link href={`/ledger?entry=${item.entryId}`} className={linkStyle}>{itemLabel(item)}</Link>
                    </li>
                  ))}
                </ul>,
              ] as const]),
          ["Matched by", personName(books, match.by)],
          ["Matched on", dateTime(match.at)],
        ]}
      />
      {payout && <PayoutContents books={books} payout={payout} />}
      <EntryHistory books={books} entries={lineEntries(books, line)} />
    </DrawerLayout>
  );
}
