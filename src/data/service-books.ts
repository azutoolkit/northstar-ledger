import { type Books, findById } from "@/ledger/books";
import type { IsoDate } from "@/ledger/calendar";
import { type Command, applyCommand } from "@/ledger/commands";
import { type InvoicePayment, invoiceTotal } from "@/ledger/invoices";
import { type Cents, cents } from "@/ledger/money";
import type { Movement, Payout, Service } from "@/ledger/payouts";
import { NOW } from "./clock";
import { sampleBooks } from "./seed";

/** The sample company after its customers began to pay online. For tests: a server puts such rows in the books by itself. */
export function serviceBooks(): Books {
  let books = sampleBooks();
  const run = (command: Command): void => {
    const applied = applyCommand(books, command, { actorId: "tom", now: NOW });
    if (!applied.ok) throw new Error(applied.error.message);
    books = applied.value.books;
  };

  /** An invoice that was paid online in full, and where the money is. */
  const paid = (id: string, unitPrice: number, service: Service, fee: number | undefined, payoutId?: string): Cents => {
    const customer = books.customers[Number(id.slice(2)) % books.customers.length];
    if (!customer) throw new Error("The sample has no customers");
    const terms = { customerId: customer.id, issueDate: "2026-12-10", dueDate: "2027-01-09", items: [{ description: "Gift box", quantity: 1, unitPrice: cents(unitPrice) }], taxBps: books.policy.salesTaxBps } as const;
    run({ type: "finalize_invoice", invoiceId: id, revision: 0, terms });
    const invoice = findById(books.invoices, id);
    if (!invoice) throw new Error("The invoice is missing");
    const amount = invoiceTotal(invoice);
    run({ type: "record_payment", invoiceId: id, revision: 1, amount, on: "2026-12-16" });
    const online: Partial<InvoicePayment> = { service, ...(fee === undefined ? {} : { fee: cents(fee) }), ...(payoutId ? { payoutId } : {}) };
    books = { ...books, invoices: books.invoices.map((one) => (one.id === id ? { ...one, payments: one.payments.map((payment) => ({ ...payment, ...online })) } : one)) };
    return amount;
  };
  const moved = (id: string, amount: number, fee: number, more: Partial<Movement> & Pick<Movement, "kind">): number => {
    books = { ...books, movements: [...books.movements, { id, service: "square", on: "2026-12-18", amount: cents(amount), fee: cents(fee), revision: 1, ...more }] };
    return amount - fee;
  };
  const sent = (id: string, amount: number, on: IsoDate, words: string | null, more: Partial<Payout> = {}): void => {
    books = { ...books, payouts: [...books.payouts, { id, service: "square", on, amount: cents(amount), left: cents(0), status: "SENT", ...more }] };
    if (words === null) return;
    books = {
      ...books,
      bankBalance: cents(books.bankBalance + amount),
      bankLines: [...books.bankLines, { id: `bank-${id}`, on, amount: cents(amount), description: words, revision: 1 }],
    };
  };

  const plain = paid("s-1", 100_00, "square", 3_43, "po-plain") - 3_43 + paid("s-2", 250_00, "square", 8_13, "po-plain") - 8_13;
  sent("po-plain", plain, "2026-12-18", "SQUARE INC 881");

  const refunded = paid("s-3", 50_00, "square", 1_87, "po-below") - 1_87 + moved("mv-refund", -108_00, 0, { kind: "REFUND", invoiceId: "s-1", payoutId: "po-below" });
  sent("po-below", refunded, "2026-12-21", "SQUARE INC 902");

  const mixed = paid("s-4", 80_00, "square", 2_81, "po-mixed") - 2_81 +
    moved("mv-shop", 40_00, 1_30, { kind: "OTHER", payoutId: "po-mixed" }) + moved("mv-fee", 0, 50, { kind: "FEE", payoutId: "po-mixed" });
  sent("po-mixed", mixed, "2026-12-22", "SQUARE INC 915");

  paid("s-5", 30_00, "square", undefined);
  sent("po-failed", 10_00, "2026-12-17", null, { status: "FAILED" });

  const first = paid("s-6", 120_00, "paypal", 4_26, "wd-1") - 4_26;
  sent("wd-1", 100_00, "2026-12-18", "PAYPAL TRANSFER", { service: "paypal", left: cents(first - 100_00) });
  const second = first - 100_00 + paid("s-7", 60_00, "paypal", 2_37, "wd-2") - 2_37 +
    moved("mv-part", -29_60, 0, { kind: "REFUND", service: "paypal", invoiceId: "s-6", payoutId: "wd-2" });
  sent("wd-2", 50_00, "2026-12-22", "PAYPAL TRANSFER", { service: "paypal", previousId: "wd-1", left: cents(second - 50_00) });

  moved("mv-dispute", -135_00, 15_00, { kind: "DISPUTE", invoiceId: "s-2", on: "2026-11-30" });
  moved("mv-twice", 86_40, 2_81, { kind: "PAYMENT", invoiceId: "s-4" });
  moved("mv-ahead", 90_00, 2_91, { kind: "PAYMENT" });
  run({ type: "post_movement", movementId: "mv-ahead", revision: 1, how: { kind: "deposit", customerId: "parallel" } });
  moved("mv-ahead-back", -40_00, 0, { kind: "REFUND", depositId: "deposit-mv-ahead-r1" });
  const ask = (requestId: string, customerId: string, amount: number): void =>
    run({ type: "request_deposit", requestId, customerId, amount: cents(amount), description: "Reserve the spring harvest", dueDate: "2027-01-15" });
  ask("ask-paid", "parallel", 150_00);
  moved("mv-asked", 150_00, 4_65, { kind: "PAYMENT", requestId: "ask-paid" });
  run({ type: "post_movement", movementId: "mv-asked", revision: 1, how: { kind: "deposit", customerId: "parallel" } });
  // Paid at two services at once, and the second one was given back there.
  moved("mv-asked-twice", 150_00, 5_73, { kind: "PAYMENT", service: "paypal", requestId: "ask-paid" });
  moved("mv-asked-back", -150_00, 0, { kind: "REFUND", service: "paypal", requestId: "ask-paid", paymentId: "mv-asked-twice" });
  ask("ask-open", "oakline", 75_00);
  moved("mv-asked-open", 75_00, 2_48, { kind: "PAYMENT", requestId: "ask-open" });
  moved("mv-above", -60_00, 0, { kind: "REFUND", invoiceId: "s-3" });
  moved("mv-large", 12_500_00, 0, { kind: "OTHER" });
  return books;
}
