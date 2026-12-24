"use client";

import { useCallback, useMemo } from "react";
import { useLedger } from "@/data/use-ledger";
import { type Books, customerName } from "@/ledger/books";
import { type Invoice, invoiceLabel, invoiceTotal } from "@/ledger/invoices";
import type { InvoiceCommand, InvoiceOutcome } from "@/ledger/invoicing";
import { formatMoney } from "@/ledger/money";
import { useToasts } from "@/ui/toast";

function sentence(books: Books, { did, invoice }: InvoiceOutcome): string {
  const name = customerName(books, invoice.customerId);
  switch (did) {
    case "save_invoice":
      return `Draft for ${name} saved`;
    case "finalize_invoice":
      return `Invoice ${invoice.number} finalized. ${name} owes ${formatMoney(invoiceTotal(invoice))}.`;
    case "record_payment":
      return `Recorded ${formatMoney(invoice.payments.at(-1)?.amount ?? invoiceTotal(invoice))} from ${name}`;
    case "reverse_payment":
      return `Payment taken back. ${invoiceLabel(invoice)} is owed again.`;
    case "credit_invoice":
      return `Credited ${formatMoney(invoice.credits.at(-1)?.amount ?? invoiceTotal(invoice))} to ${name}`;
    case "void_invoice":
      return invoice.number === null ? "Draft discarded" : `Invoice ${invoice.number} voided`;
    case "write_off_invoice":
      return `${invoiceLabel(invoice)} written off`;
  }
}

/** Runs an invoice command and says what happened. Answers whether it went through. */
export function useInvoiceCommands() {
  const { books, run } = useLedger();
  const { show } = useToasts();

  const refuse = useCallback((message: string) => show({ text: message, tone: "problem" }), [show]);

  const send = useCallback(
    function send(command: InvoiceCommand): boolean {
      const result = run(command);
      if (!result.ok) {
        refuse(result.error.message);
        return false;
      }
      if (result.value.kind !== "invoice" || !books) return true;
      const { did, invoice } = result.value;
      const payment = did === "record_payment" ? invoice.payments.at(-1) : undefined;
      const undo = (target: Invoice, paymentId: string) => () =>
        void send({ type: "reverse_payment", invoiceId: target.id, revision: target.revision, paymentId });
      show({
        text: sentence(books, result.value),
        ...(payment ? { action: { label: "Undo", shortcut: "Z", run: undo(invoice, payment.id) } } : {}),
      });
      return true;
    },
    [books, refuse, run, show],
  );

  return useMemo(() => ({ send, refuse }), [send, refuse]);
}
