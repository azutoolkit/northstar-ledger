"use client";

import { ArrowRight, Eye, OctagonAlert } from "lucide-react";
import Link from "next/link";
import type { ReactNode } from "react";
import { today } from "@/data/clock";
import type { Vendor } from "@/ledger/books";
import { formatMoney } from "@/ledger/money";
import type { BankChanged, Doubt, HardStop } from "@/ledger/policy";
import { longDate, maskedAccount, shortDate } from "@/features/shared/format";
import { Button } from "@/ui/button";
import { cx } from "@/ui/cx";

interface StopNoticeProps {
  readonly stop: HardStop;
  readonly vendor: string;
  readonly bankConfirmed: boolean;
  readonly onConfirmBank: (confirmed: boolean) => void;
  readonly onUseToday: () => void;
}

export function StopNotice({ stop, vendor, bankConfirmed, onConfirmBank, onUseToday }: StopNoticeProps) {
  switch (stop.kind) {
    case "duplicate":
      return (
        <Notice title={`Bill ${stop.bill.number} is already in the books`}>
          <p>It was recorded on {longDate(stop.bill.billDate)}. Paying this one would pay {vendor} twice, so it can only be rejected.</p>
          <Link href={`/bills?bill=${stop.bill.id}`} className={NOTICE_LINK}>
            See the recorded bill
          </Link>
        </Notice>
      );
    case "duplicate_credit":
      return (
        <Notice title={`Credit ${stop.credit.number} is already in the books`}>
          <p>It was recorded for {longDate(stop.credit.on)}. Using it twice would leave a bill of {vendor} short, so this one can only be rejected.</p>
          <Link href={`/bills?credit=${stop.credit.id}`} className={NOTICE_LINK}>See the recorded credit</Link>
        </Notice>
      );
    case "bank":
      if (!stop.onFile) return <FirstAccount account={stop.onBill} vendor={vendor} confirmed={bankConfirmed} onConfirm={onConfirmBank} />;
      return (
        <Notice title="The bank account changed">
          <FromTo from={stop.onFile} to={stop.onBill} />
          <Confirm checked={bankConfirmed} onChange={onConfirmBank}>
            I called {vendor} on a number we already had, and they confirmed the new account.
          </Confirm>
        </Notice>
      );
    case "period":
      return (
        <Notice title="The posting date is in a closed period">
          <p>Post it on a date in an open period. The bill keeps its own date.</p>
          <Button className="mt-3" onClick={onUseToday}>
            Post on {shortDate(today())}
          </Button>
        </Notice>
      );
  }
}

function FromTo({ from, to }: BankChanged) {
  return (
    <p className="figures flex items-center gap-3 text-ink">
      <span className="sr-only">From </span>
      {maskedAccount(from)}
      <ArrowRight aria-hidden className="size-3.5 text-muted" />
      <span className="sr-only"> to </span>
      {maskedAccount(to)}
    </p>
  );
}

/** For whoever approves second, and for whoever looks later: the account money goes to is not the one it went to before. */
export function BankNote({ change, vendor, confirmedBy }: { readonly change: BankChanged; readonly vendor: string; readonly confirmedBy: string }) {
  return (
    <Notice tone="look" title={change.from ? "The bank account changed" : "No bank account was on record"}>
      {change.from ? <FromTo {...change} /> : <p className="figures text-ink">{maskedAccount(change.to)}</p>}
      <p className="mt-1">{confirmedBy} confirmed it with {vendor}.</p>
    </Notice>
  );
}

/** Why a person has to look at a bill that is otherwise in order. */
export function DoubtNotice({ doubt, vendor }: { readonly doubt: Doubt; readonly vendor: Vendor }) {
  switch (doubt.kind) {
    case "no_account":
      return (
        <Notice tone="look" title="No bank account on this bill">
          {doubt.onFile ? (
            <p>The one we know for {vendor.name} is <span className="figures text-ink">{maskedAccount(doubt.onFile)}</span>. Look at the bill if you expected another.</p>
          ) : (
            <p>We know none for {vendor.name} yet. Ask them on a number that is not from this bill.</p>
          )}
        </Notice>
      );
    case "similar_bill":
      return (
        <Notice tone="look" title={`This may be bill ${doubt.bill.number} again`}>
          <p>That one is dated {longDate(doubt.bill.billDate)} and comes to {formatMoney(doubt.bill.amount)}.</p>
          <Link href={`/bills?bill=${doubt.bill.id}`} className={NOTICE_LINK}>See the recorded bill</Link>
        </Notice>
      );
    case "similar_credit":
      return (
        <Notice tone="look" title={`This may be credit ${doubt.credit.number} again`}>
          <p>That one is dated {longDate(doubt.credit.on)} and comes to {formatMoney(doubt.credit.amount)}.</p>
          <Link href={`/bills?credit=${doubt.credit.id}`} className={NOTICE_LINK}>See the recorded credit</Link>
        </Notice>
      );
    case "similar_proposal":
      return (
        <Notice tone="look" title={doubt.proposal.status === "REJECTED" ? "One like this was rejected" : "Another like this is waiting"}>
          <p>Bill {doubt.proposal.billNumber}, dated {longDate(doubt.proposal.billDate)}, for {formatMoney(doubt.proposal.amount)}.{doubt.proposal.rejection && ` The reason was: ${doubt.proposal.rejection.reason}`}</p>
        </Notice>
      );
    case "similar_vendor":
      return (
        <Notice tone="look" title={`We also know ${doubt.vendor.name}`}>
          <p>Only the kind of company differs. Check that this bill is really from {vendor.name}.</p>
        </Notice>
      );
    case "split":
      return (
        <Notice tone="look" title="Split over several accounts">
          <p>Look at the entry below. Edit the bill to change what each account takes.</p>
        </Notice>
      );
    case "typed":
      return (
        <Notice tone="look" title="Typed in, without a document">
          <p>Nothing here can be compared with the bill itself. Ask for it if you have not seen it.</p>
        </Notice>
      );
    case "retired_account":
      return (
        <Notice tone="look" title={`${doubt.name} is retired`}>
          <p>The last bill from {vendor.name} went there. Check which account this one belongs to.</p>
        </Notice>
      );
  }
}

const NOTICE_LINK = "mt-3 inline-block font-medium text-ink underline decoration-line-strong underline-offset-4 hover:decoration-current";

interface FirstAccountProps {
  readonly account: string;
  readonly vendor: string;
  readonly confirmed: boolean;
  readonly onConfirm: (confirmed: boolean) => void;
}

function FirstAccount({ account, vendor, confirmed, onConfirm }: FirstAccountProps) {
  return (
    <Notice title="The bank account is new">
      <p>
        We have no account for {vendor} yet. This bill asks for <span className="figures text-ink">{maskedAccount(account)}</span>.
      </p>
      <Confirm checked={confirmed} onChange={onConfirm}>
        I called {vendor} on a number that is not from this bill, and they confirmed the account.
      </Confirm>
    </Notice>
  );
}

interface ConfirmProps {
  readonly checked: boolean;
  readonly onChange: (checked: boolean) => void;
  readonly children: ReactNode;
}

function Confirm({ checked, onChange, children }: ConfirmProps) {
  return (
    <label className="mt-3 flex items-start gap-3 text-ink">
      <input type="checkbox" checked={checked} onChange={(event) => onChange(event.target.checked)} className="mt-0.5 size-4 shrink-0 accent-accent" />
      <span>{children}</span>
    </label>
  );
}

/** `stop`: nothing goes on before this is resolved. `look`: somebody should know before they decide. */
function Notice({ tone = "stop", title, children }: { readonly tone?: "stop" | "look"; readonly title: string; readonly children: ReactNode }) {
  const [Icon, wash, ink] = tone === "stop" ? ([OctagonAlert, "bg-stop-wash", "text-stop"] as const) : ([Eye, "border", "text-ink"] as const);
  return (
    <section className={cx("mb-5 flex gap-3 rounded-xl p-4", wash)}>
      <Icon aria-hidden className={cx("mt-0.5 size-4 shrink-0", ink)} />
      <div className="text-pretty text-muted">
        <h3 className={cx("mb-1 font-medium", ink)}>{title}</h3>
        {children}
      </div>
    </section>
  );
}
