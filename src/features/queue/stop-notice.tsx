"use client";

import { ArrowRight, OctagonAlert } from "lucide-react";
import Link from "next/link";
import type { ReactNode } from "react";
import { today } from "@/data/clock";
import type { HardStop } from "@/ledger/policy";
import { longDate, maskedAccount, shortDate } from "@/features/shared/format";
import { Button } from "@/ui/button";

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
          <Link href={`/bills?bill=${stop.bill.id}`} className="mt-3 inline-block font-medium text-ink underline decoration-line-strong underline-offset-4 hover:decoration-current">
            See the recorded bill
          </Link>
        </Notice>
      );
    case "bank":
      if (!stop.onFile) return <FirstAccount account={stop.onBill} vendor={vendor} confirmed={bankConfirmed} onConfirm={onConfirmBank} />;
      return (
        <Notice title="The bank account changed">
          <p className="figures flex items-center gap-3 text-ink">
            <span className="sr-only">From </span>
            {maskedAccount(stop.onFile)}
            <ArrowRight aria-hidden className="size-3.5 text-muted" />
            <span className="sr-only"> to </span>
            {maskedAccount(stop.onBill)}
          </p>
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

function Notice({ title, children }: { readonly title: string; readonly children: ReactNode }) {
  return (
    <section className="mb-5 flex gap-3 rounded-xl bg-stop-wash p-4">
      <OctagonAlert aria-hidden className="mt-0.5 size-4 shrink-0 text-stop" />
      <div className="text-pretty text-muted">
        <h3 className="mb-1 font-medium text-stop">{title}</h3>
        {children}
      </div>
    </section>
  );
}
