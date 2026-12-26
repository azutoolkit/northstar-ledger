import { type AccountCode, revenueAccounts } from "@/ledger/accounts";
import type { Books } from "@/ledger/books";
import type { InvoiceItem } from "@/ledger/invoices";
import { MAX_QUANTITY, MAX_UNIT_PRICE } from "@/ledger/invoicing";
import { type Cents, ZERO, cents, formatMoney, parseMoney } from "@/ledger/money";

/** One item as it is typed, which may not make sense yet. */
export interface TypedItem {
  readonly key: string;
  readonly description: string;
  readonly quantity: string;
  readonly unitPrice: string;
  readonly account: AccountCode;
}

export type ItemErrors = Partial<Record<"description" | "quantity" | "unitPrice" | "account", string>>;

/** What an item is for when it does not say. */
const USUAL: AccountCode = "4010";

export const blankItem = (): TypedItem => ({ key: crypto.randomUUID(), description: "", quantity: "1", unitPrice: "", account: USUAL });

export const typedItems = (items: readonly InvoiceItem[]): readonly TypedItem[] =>
  items.map((item, index) => ({
    key: String(index), description: item.description, quantity: String(item.quantity), unitPrice: formatMoney(item.unitPrice), account: item.account ?? USUAL,
  }));

/** To tell whether anything changed. */
export const contentOfItems = (items: readonly TypedItem[]) => items.map(({ description, quantity, unitPrice, account }) => [description, quantity, unitPrice, account]);

const readQuantity = (text: string): number | null => {
  const value = /^\d{1,4}$/.test(text.trim()) ? Number(text) : 0;
  return value >= 1 && value <= MAX_QUANTITY ? value : null;
};

const readPrice = (text: string): Cents | null => {
  const value = parseMoney(text);
  return value && value <= MAX_UNIT_PRICE ? value : null;
};

/** What the item comes to so far, or nothing while it cannot be told. */
export const typedItemTotal = (item: TypedItem): Cents => cents((readQuantity(item.quantity) ?? 0) * (readPrice(item.unitPrice) ?? ZERO));

function readItem(books: Books, item: TypedItem): { errors: ItemErrors; item: InvoiceItem | null } {
  const description = item.description.trim();
  const quantity = readQuantity(item.quantity);
  const unitPrice = readPrice(item.unitPrice);
  const isInUse = revenueAccounts(books.accounts).some(({ code }) => code === item.account);
  return {
    errors: {
      ...(description ? {} : { description: "Say what this is" }),
      ...(quantity ? {} : { quantity: "A whole number" }),
      ...(unitPrice ? {} : { unitPrice: "Like 1,250.00" }),
      ...(isInUse ? {} : { account: "Choose an account that is in use" }),
    },
    item: description && quantity && unitPrice && isInUse ? { description, quantity, unitPrice, ...(item.account === USUAL ? {} : { account: item.account }) } : null,
  };
}

/** The items, once every one of them makes sense. */
export function readItems(books: Books, typed: readonly TypedItem[]): { readonly items: readonly InvoiceItem[] | null; readonly errors: readonly ItemErrors[] } {
  const rows = typed.map((item) => readItem(books, item));
  const items = rows.flatMap(({ item }) => (item ? [item] : []));
  return { items: items.length === rows.length ? items : null, errors: rows.map(({ errors }) => errors) };
}
