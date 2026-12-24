import type { Invoice } from "@/ledger/invoices";

export const invoiceLabel = (invoice: Invoice): string => (invoice.number === null ? "Draft invoice" : `Invoice ${invoice.number}`);

/** A draft that was thrown away. It never reached the ledger, so no list mentions it. */
export const isDiscarded = (invoice: Invoice): boolean => invoice.state === "VOID" && invoice.number === null;

export const percent = (bps: number): string => `${bps / 100}%`;
