import Link from "next/link";
import { type Books, personName } from "@/ledger/books";
import type { Invoice } from "@/ledger/invoices";
import { linkStyle } from "@/features/shared/link-style";

/** No person wrote this one: it came back on its day, and somebody set that up. */
export const RepeatingLink = ({ books, invoice }: { readonly books: Books; readonly invoice: Invoice }) => (
  <>
    <Link href={`/customers/${encodeURIComponent(invoice.customerId)}?repeating=${encodeURIComponent(invoice.repeatingId ?? "")}`} className={linkStyle}>A repeating invoice</Link>
    {` of ${personName(books, invoice.preparedBy)}`}
  </>
);
