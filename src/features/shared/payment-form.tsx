"use client";

import type { FormEvent } from "react";
import { today } from "@/data/clock";
import type { Books } from "@/ledger/books";
import { type IsoDate, isIsoDate, isPeriodOpen } from "@/ledger/calendar";
import { type Cents, formatMoney, parseMoney } from "@/ledger/money";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";

export function readAmount(text: string, due: Cents): { readonly value: Cents | null; readonly error?: string } {
  const value = parseMoney(text);
  if (!value) return { value: null, error: "Enter an amount like 1,250.00" };
  return value > due ? { value: null, error: `Only ${formatMoney(due)} is owed` } : { value };
}

export interface AmountFormProps {
  readonly amountText: string;
  readonly amountError: string | undefined;
  readonly onAmount: (text: string) => void;
  readonly onCancel: () => void;
  readonly onSubmit: () => void;
}

/** Where somebody starts typing, unless the form asks something else first. */
export function AmountField({ amountText, amountError, onAmount, isFirst = true }: Pick<AmountFormProps, "amountText" | "amountError" | "onAmount"> & { readonly isFirst?: boolean }) {
  return (
    <Field label="Amount" error={amountError}>
      {({ className, ...control }) => (
        <input {...control} autoFocus={isFirst} inputMode="decimal" autoComplete="off" value={amountText} onChange={(event) => onAmount(event.target.value)} className={`${className} figures text-right`} />
      )}
    </Field>
  );
}

export const submitting = (submit: () => void) => (event: FormEvent) => {
  event.preventDefault();
  submit();
};

interface PaymentFormProps extends AmountFormProps {
  readonly periods: Books["periods"];
  readonly of: "invoice" | "bill";
  readonly dateLabel: string;
  /** The date of what is being paid. */
  readonly notBefore: IsoDate;
  readonly date: string;
  readonly onDate: (date: string) => void;
}

function paymentDateError({ periods, of, notBefore, date }: Pick<PaymentFormProps, "periods" | "of" | "notBefore" | "date">): string | undefined {
  if (!isIsoDate(date)) return "Enter a date";
  if (date > today()) return "This date is in the future";
  if (date < notBefore) return `This is before the ${of}`;
  return isPeriodOpen(periods, date) ? undefined : "This date is in a closed period";
}

export function PaymentForm({ periods, of, dateLabel, notBefore, date, onDate, onCancel, onSubmit, ...amount }: PaymentFormProps) {
  const dateError = paymentDateError({ periods, of, notBefore, date });
  return (
    <form noValidate onSubmit={submitting(onSubmit)}>
      <div className="grid grid-cols-2 gap-3">
        <AmountField {...amount} />
        <Field label={dateLabel} error={dateError}>
          {(control) => <input {...control} type="date" value={date} onChange={(event) => onDate(event.target.value)} />}
        </Field>
      </div>
      <div className="mt-3 flex justify-end gap-2">
        <Button variant="ghost" onClick={onCancel}>Cancel</Button>
        <Button type="submit" variant="primary" disabled={Boolean(amount.amountError ?? dateError)}>Record payment</Button>
      </div>
    </form>
  );
}
