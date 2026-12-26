"use client";

import { ChevronRight } from "lucide-react";
import Link from "next/link";
import { useState } from "react";
import { useLedger } from "@/data/use-ledger";
import { useCardMark, useVendorPayments } from "@/data/use-vendor-totals";
import { mediumDate } from "@/features/shared/format";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { ZERO } from "@/ledger/money";
import { FORM_NAMES, type FormRow, type VendorPayment } from "@/ledger/vendor-tax";
import { Button } from "@/ui/button";
import { cx } from "@/ui/cx";
import { useToasts } from "@/ui/toast";

interface TaxRowsProps {
  readonly title: string;
  readonly year: number;
  readonly rows: readonly FormRow[];
  readonly note?: string | undefined;
  /** What to say when there are no rows. */
  readonly none?: string;
}

/** Vendors with what they were paid in the year. One opens to the payments it is made of. */
export function TaxRows({ title, year, rows, note, none }: TaxRowsProps) {
  return (
    <section className="mt-10">
      <h2 className="px-3 text-base font-medium">{title}</h2>
      {note && <p className="mt-1 max-w-prose px-3 text-pretty text-muted">{note}</p>}
      {rows.length === 0 && none && <p className="mt-1 px-3 text-muted">{none}</p>}
      <ul className="mt-2">
        {rows.map((row) => <Row key={row.vendor.id} row={row} year={year} />)}
      </ul>
    </section>
  );
}

function Row({ row: { vendor, total, counted, missing, reaches }, year }: { readonly row: FormRow; readonly year: number }) {
  const [isOpen, setOpen] = useState(false);
  const form = vendor.taxForm === "SERVICES" || vendor.taxForm === "RENT" ? FORM_NAMES[vendor.taxForm] : null;
  return (
    <li className="border-b last:border-b-0">
      <button
        type="button" aria-expanded={isOpen} onClick={() => setOpen(!isOpen)}
        className="grid min-h-16 w-full grid-cols-[auto_1fr_auto] items-center gap-x-2 rounded-lg px-3 py-3 text-left transition -outline-offset-2 hover:bg-hover active:bg-selected"
      >
        <ChevronRight aria-hidden className={cx("size-4 shrink-0 text-muted transition-transform print:hidden", isOpen && "rotate-90")} />
        <span className="min-w-0">
          <span className="block font-medium wrap-anywhere">{vendor.name}</span>
          {form && (
            <span className="mt-0.5 block text-pretty text-muted">
              {form}{missing.length > 0 && <span className={cx(reaches && "text-stop")}>, no {missing.join(", no ")}</span>}
            </span>
          )}
        </span>
        <span className="text-right">
          <Money amount={counted} className="block text-base font-medium" />
          {total.byCard > 0 && <span className="mt-0.5 block text-muted"><Money amount={total.byCard} /> by card</span>}
          {total.refunded > 0 && <span className="mt-0.5 block text-muted"><Money amount={total.refunded} /> sent back</span>}
        </span>
      </button>
      {isOpen && (
        <div className="pr-3 pb-4 pl-9">
          {total.refunded > 0 && <p className="mb-2 max-w-prose text-pretty text-muted">They sent money back for a credit. Whether that lowers the form is for you to say, so it is not taken off.</p>}
          <Payments vendorId={vendor.id} name={vendor.name} year={year} isEmpty={total.paid === ZERO} />
          <Link href={`/vendors/${encodeURIComponent(vendor.id)}`} className={cx(linkStyle, "mt-3 inline-block print:hidden")}>{vendor.taxForm ? "Change their details" : "Say whether they get a form"}</Link>
        </div>
      )}
    </li>
  );
}

function Payments({ vendorId, name, year, isEmpty }: { readonly vendorId: string; readonly name: string; readonly year: number; readonly isEmpty: boolean }) {
  const { mayChange } = useLedger();
  const { payments, isFailed, reload } = useVendorPayments(vendorId, year);
  const { marking, mark } = useCardMark();
  const { show } = useToasts();
  const toggle = async (payment: VendorPayment, byCard: boolean) => {
    const result = await mark(payment, byCard);
    if (!result.ok) show({ text: result.error.message, tone: "problem" });
  };
  if (isFailed) return <p>The payments could not be loaded. <Button variant="ghost" onClick={reload}>Try again</Button></p>;
  if (!payments) return <p role="status" className="text-muted">Loading the payments</p>;
  if (isEmpty) return <p className="text-muted">Nothing was paid in {year}.</p>;
  return (
    <ul aria-label={`Payments to ${name}`}>
      {payments.map((payment) => (
        <li key={payment.id} className="grid grid-cols-[1fr_auto] items-center gap-x-4 gap-y-1 py-2 sm:grid-cols-[1fr_13rem_7rem]">
          <span className="min-w-0">
            <Link href={`/bills?bill=${encodeURIComponent(payment.billId)}`} className={linkStyle}>Bill {payment.number}</Link>
            <span className="block text-muted">{mediumDate(payment.on)}</span>
          </span>
          <span className="order-last col-span-2 text-muted sm:order-none sm:col-span-1">
            {payment.via ? (
              "Sent to their bank account"
            ) : (
              <label className="inline-flex min-h-6 items-center gap-2">
                <input
                  type="checkbox" className="size-4 accent-accent" checked={payment.byCard === true} disabled={!mayChange || marking !== null}
                  onChange={(event) => void toggle(payment, event.target.checked)}
                />
                Paid by card or PayPal
              </label>
            )}
          </span>
          <Money amount={payment.amount} className="text-right" />
        </li>
      ))}
    </ul>
  );
}
