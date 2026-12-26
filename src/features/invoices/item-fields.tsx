import { Plus, X } from "lucide-react";
import { isAccountCode, revenueAccounts } from "@/ledger/accounts";
import type { Books } from "@/ledger/books";
import { MAX_ITEMS } from "@/ledger/invoicing";
import { formatMoney } from "@/ledger/money";
import { AccountOptions } from "@/features/shared/account-options";
import { Section } from "@/features/shared/facts";
import { Button, IconButton } from "@/ui/button";
import { Field } from "@/ui/field";
import { type ItemErrors, type TypedItem, blankItem, typedItemTotal } from "./typed-items";

interface ItemFieldsProps {
  readonly books: Books;
  readonly items: readonly TypedItem[];
  /** One for each item. */
  readonly errors: readonly ItemErrors[];
  readonly showErrors: boolean;
  readonly onChange: (items: readonly TypedItem[]) => void;
}

/** What is billed: some things, how many of each, and what one costs. */
export function ItemFields({ books, items, errors, showErrors, onChange }: ItemFieldsProps) {
  const accounts = revenueAccounts(books.accounts);
  const setItem = (key: string, fields: Partial<Omit<TypedItem, "key">>) => onChange(items.map((item) => (item.key === key ? { ...item, ...fields } : item)));
  return (
    <Section title="Items">
      <ol className="space-y-5">
        {items.map((item, index) => {
          const wrong = showErrors ? errors[index] : undefined;
          return (
            <li key={item.key}>
              <fieldset>
                <legend className="sr-only">Item {index + 1}</legend>
                <div className="flex items-start gap-1">
                  <div className="min-w-0 flex-1">
                    <Field label="Description" error={wrong?.description}>
                      {(control) => (
                        <input {...control} autoComplete="off" maxLength={120} value={item.description} onChange={(event) => setItem(item.key, { description: event.target.value })} />
                      )}
                    </Field>
                  </div>
                  {items.length > 1 && (
                    <IconButton label={`Remove item ${index + 1}`} className="mt-6.5 -mr-2" onClick={() => onChange(items.filter(({ key }) => key !== item.key))}>
                      <X className="size-4" />
                    </IconButton>
                  )}
                </div>
                <div className="mt-3 grid grid-cols-[5.5rem_1fr_1fr] gap-x-3">
                  <Field label="Quantity" error={wrong?.quantity}>
                    {({ className, ...control }) => (
                      <input {...control} inputMode="numeric" autoComplete="off" value={item.quantity} onChange={(event) => setItem(item.key, { quantity: event.target.value })} className={`${className} figures text-right`} />
                    )}
                  </Field>
                  <Field label="Price each" error={wrong?.unitPrice}>
                    {({ className, ...control }) => (
                      <input {...control} inputMode="decimal" autoComplete="off" placeholder="0.00" value={item.unitPrice} onChange={(event) => setItem(item.key, { unitPrice: event.target.value })} className={`${className} figures text-right`} />
                    )}
                  </Field>
                  <div className="min-w-0 text-right">
                    <p className="mb-1.5 text-muted">Amount</p>
                    <p className="figures truncate leading-9">{formatMoney(typedItemTotal(item))}</p>
                  </div>
                </div>
                {/* Most companies sell one kind of thing, and are not asked. */}
                {(accounts.length > 1 || wrong?.account) && (
                  <div className="mt-3">
                    <Field label="Account" error={wrong?.account}>
                      {(control) => (
                        <select {...control} value={item.account} onChange={(event) => { const chosen = event.target.value; if (isAccountCode(chosen)) setItem(item.key, { account: chosen }); }}>
                          <AccountOptions accounts={accounts} all={books.accounts} chosen={item.account} />
                        </select>
                      )}
                    </Field>
                  </div>
                )}
              </fieldset>
            </li>
          );
        })}
      </ol>
      {items.length < MAX_ITEMS && (
        <Button variant="ghost" className="mt-3 -ml-3" onClick={() => onChange([...items, blankItem()])}>
          <Plus aria-hidden className="size-4" />
          Add item
        </Button>
      )}
    </Section>
  );
}
