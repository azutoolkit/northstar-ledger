import type { Books } from "@/ledger/books";
import { type Cents, cents } from "@/ledger/money";
import { missingAtPlaid } from "@/ledger/payment-runs";
import { dateTime } from "@/features/shared/format";
import { Money } from "@/features/shared/money";

/** What has to happen before this much can leave through Plaid. */
export function PlaidNeed({ books, amount }: { readonly books: Books; readonly amount: Cents }) {
  const missing = missingAtPlaid(books, amount);
  return (
    <p className="text-pretty text-muted">
      {missing === null
        ? "Plaid pays from money that lies there. Northstar has not heard yet how much that is."
        : missing === 0
          ? books.plaid && amount > books.plaid.available ? "The money for this is on its way to Plaid. The payments leave when it is there." : "There is enough money at Plaid, so this leaves within minutes."
          : <>When this is released, <Money amount={missing} className="font-medium text-ink" /> moves from your bank to Plaid first. The payments leave when it is there, after about four business days.</>}
    </p>
  );
}

/** What lies at Plaid, as Plaid says itself. */
export function PlaidMoneyLine({ books: { plaid } }: { readonly books: Books }) {
  if (!plaid) return null;
  const { available, arriving, checkedAt, difference } = plaid;
  return (
    <section aria-label="Money at Plaid" className="mb-6 px-3">
      <p>
        <Money amount={available} className="font-medium" /> at Plaid{arriving > 0 && <>, and <Money amount={arriving} /> on its way there</>}
      </p>
      <p className="text-muted">Asked {dateTime(checkedAt)}</p>
      {difference !== undefined && (
        <p className="mt-2 max-w-2xl text-pretty text-stop">
          That is <Money amount={cents(Math.abs(difference))} /> {difference > 0 ? "more" : "less"} than these books say. Look in Plaid&rsquo;s dashboard for payments or fees that were not made from here, and write them down in the ledger.
        </p>
      )}
    </section>
  );
}
