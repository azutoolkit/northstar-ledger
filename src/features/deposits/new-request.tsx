"use client";

import { useState } from "react";
import { today } from "@/data/clock";
import { addDays, isIsoDate } from "@/ledger/calendar";
import { LONGEST_DESCRIPTION } from "@/ledger/deposit-requests";
import type { Customer } from "@/ledger/invoices";
import { parseMoney } from "@/ledger/money";
import { AmountField, submitting } from "@/features/shared/payment-form";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { DrawerLayout } from "@/ui/sheet";
import { useRequestCommands } from "./use-request-commands";

export const NEW_REQUEST = "new";

interface NewRequestProps {
  readonly customer: Customer;
  readonly onMade: (requestId: string) => void;
  readonly onCancel: () => void;
}

export function NewRequest({ customer, onMade, onCancel }: NewRequestProps) {
  const send = useRequestCommands();
  const [requestId] = useState(() => crypto.randomUUID());
  const [amountText, setAmountText] = useState("");
  const [description, setDescription] = useState("");
  const [dueDate, setDueDate] = useState<string>(() => addDays(today(), customer.termsDays));
  const amount = parseMoney(amountText);
  const amountError = amountText !== "" && !amount ? "Enter an amount like 1,250.00" : undefined;
  const dateError = !isIsoDate(dueDate) ? "Enter a date" : dueDate < today() ? "This date has passed" : undefined;

  const ask = () => {
    if (!amount || !isIsoDate(dueDate)) return;
    const request = send({ type: "request_deposit", requestId, customerId: customer.id, amount, description, dueDate });
    if (request) onMade(request.id);
  };

  return (
    <DrawerLayout title="Ask for a deposit" subtitle={customer.name}>
      <form noValidate onSubmit={submitting(ask)} className="mt-2 space-y-4">
        <div className="grid grid-cols-2 gap-3">
          <AmountField amountText={amountText} amountError={amountError} onAmount={setAmountText} />
          <Field label="Pay by" error={dateError}>
            {(control) => <input {...control} type="date" value={dueDate} onChange={(event) => setDueDate(event.target.value)} />}
          </Field>
        </div>
        <Field label="What it is for">
          {(control) => <input {...control} autoComplete="off" maxLength={LONGEST_DESCRIPTION} placeholder="Half ahead for the new roaster" value={description} onChange={(event) => setDescription(event.target.value)} />}
        </Field>
        <p className="text-pretty text-muted">
          This is not an invoice, and nothing is posted before it is paid. Some states tax a deposit when it arrives. Ask your accountant whether that is so for you.
        </p>
        <div className="flex justify-end gap-2">
          <Button variant="ghost" onClick={onCancel}>Cancel</Button>
          <Button type="submit" variant="primary" disabled={!amount || !description.trim() || Boolean(dateError)}>Make request</Button>
        </div>
      </form>
    </DrawerLayout>
  );
}
