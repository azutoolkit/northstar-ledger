import { today } from "@/data/clock";
import { type Invoice, invoiceStatus } from "@/ledger/invoices";
import { dueLabel, partlyPaidLabel } from "@/features/shared/format";

export function InvoiceStatusText({ invoice }: { readonly invoice: Invoice }) {
  const status = invoiceStatus(invoice, today());
  if (status === "Overdue") return <span className="text-stop">{dueLabel(invoice.dueDate)}</span>;
  const text =
    status === "Open" ? dueLabel(invoice.dueDate) : status === "Partly paid" ? partlyPaidLabel(invoice.dueDate) : status;
  return <span className="text-muted">{text}</span>;
}
