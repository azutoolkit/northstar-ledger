import { directAccounts, findAccount } from "@/ledger/accounts";
import { type FormEvent, useState } from "react";
import { useSession } from "@/data/session";
import { useWork } from "@/data/use-work";
import type { AccountCode } from "@/ledger/accounts";
import { AccountOptions } from "@/features/shared/account-options";
import { useChart } from "@/data/use-ledger";
import type { Books } from "@/ledger/books";
import { type Cents, cents } from "@/ledger/money";
import { missingAtPlaid } from "@/ledger/payment-runs";
import { dateTime } from "@/features/shared/format";
import { Money } from "@/features/shared/money";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { useToasts } from "@/ui/toast";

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
        <Difference key={difference} difference={difference} />
      )}
    </section>
  );
}

/** Plaid does not tell of its fees, of what lay there before, or of payments made in its dashboard. An owner knows. */
function Difference({ difference }: { readonly difference: Cents }) {
  const { actor } = useSession();
  const work = useWork();
  const { show } = useToasts();
  const accounts = directAccounts(useChart());
  const [account, setAccount] = useState<AccountCode | "">("");
  const [isBusy, setBusy] = useState(false);
  const submit = async (event: FormEvent) => {
    event.preventDefault();
    if (!work || account === "") return;
    setBusy(true);
    const result = await work.ask((client, by) => client.explainPlaid({ ...by, amount: difference, account }));
    setBusy(false);
    show(result.ok ? { text: "Plaid and these books agree" } : { text: result.error.message, tone: "problem" });
  };
  return (
    <div className="mt-2 max-w-2xl">
      <p className="text-pretty text-stop">
        That is <Money amount={cents(Math.abs(difference))} /> {difference > 0 ? "more" : "less"} than these books say. Plaid&rsquo;s dashboard shows what it was:{" "}
        {difference > 0 ? "money that lay there before, for example" : "a fee, for example, or a payment that was not made from here"}.
      </p>
      {actor.access === "OWNER" ? (
        <form noValidate onSubmit={(event) => void submit(event)} className="mt-3 flex flex-wrap items-end gap-3">
          <Field label="Account it belongs to">
            {(control) => (
              <select {...control} value={account} onChange={(event) => setAccount(findAccount(accounts, event.target.value)?.code ?? "")}>
                <option value="">Choose an account</option>
                <AccountOptions accounts={accounts} />
              </select>
            )}
          </Field>
          <Button type="submit" disabled={isBusy || account === ""}>Write it down</Button>
        </form>
      ) : <p className="mt-1 text-muted">An owner can write it down here.</p>}
    </div>
  );
}
