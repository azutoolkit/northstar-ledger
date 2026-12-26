import { type Books, amountDue } from "@/ledger/books";
import { type Command, applyCommand } from "@/ledger/commands";
import { credit, debit, post } from "@/ledger/journal";
import { suggestMatch } from "@/ledger/matching";
import { type Cents, cents, sumBy } from "@/ledger/money";
import { type PaymentItem, type Way, totalOf } from "@/ledger/payment-runs";
import { payItem, saveRun } from "@/ledger/releasing";
import { payableAccount } from "@/ledger/vendor-accounts";
import { NOW, TODAY } from "./clock";
import { BANK_AGENT_ID, sampleBooks } from "./seed";

/** Bills that can be paid from here, oldest first. */
export const payableBills = (books: Books) =>
  books.bills.filter((bill) => amountDue(bill) > 0 && bill.billDate <= TODAY && payableAccount(books, bill.vendorId));

/**
 * The sample company in the middle of paying its vendors: one payment waits to be released, one was released, and two went to
 * the bank, which shows both. One of those payments came back since. Others went through Plaid, one of which came back, too. For tests.
 */
export function paymentBooks(): Books {
  let books = sampleBooks();
  const run = (command: Command): void => {
    const applied = applyCommand(books, command, { actorId: "elena", now: NOW });
    if (!applied.ok) throw new Error(applied.error.message);
    books = applied.value.books;
  };
  const show = (id: string, amount: number, description: string): void => {
    books = {
      ...books,
      bankBalance: cents(books.bankBalance + amount),
      bankLines: [...books.bankLines, { id, on: TODAY, amount: cents(amount), description, revision: 1 }],
    };
  };
  /** Part of a few bills, so that they can be paid again. */
  const prepare = (runId: string, parts: readonly (readonly [vendorId: string, amount?: number])[], way: Way = "FILE"): void => {
    const payments = parts.map(([vendorId, amount]) => {
      const bill = payableBills(books).find((candidate) => candidate.vendorId === vendorId);
      if (!bill) throw new Error(`The sample owes ${vendorId} nothing`);
      return { billId: bill.id, revision: bill.revision, amount: cents(amount ?? amountDue(bill)) };
    });
    run({ type: "prepare_payments", runId, way, payments });
  };
  const send = (runId: string): Cents => {
    run({ type: "release_payments", runId, revision: 1 });
    run({ type: "confirm_file", runId, revision: 2, on: TODAY });
    return sumBy(books.paymentRuns.filter(({ id }) => id === runId), totalOf);
  };

  const posted = (type: "SWEEP" | "BILL_PAYMENT", id: string, description: string, from: "1015" | "2010" | "2020", to: "1015" | "1030", amount: number): string => {
    const lines = [debit(to, cents(amount)), credit(from, cents(amount))];
    const entry = post(books, { postingDate: TODAY, source: { type, id }, description, lines, actorId: BANK_AGENT_ID, idempotencyKey: `${type}-${id}` }, NOW);
    if (!entry.ok) throw new Error(entry.error.message);
    books = { ...books, ...entry.value.ledger };
    return entry.value.entry.id;
  };
  /** Money that moved between the bank and Plaid, which the bank shows. */
  const sweep = (id: string, amount: number): void => {
    const entryId = amount > 0 ? posted("SWEEP", id, "Money to Plaid", "2020", "1015", amount) : posted("SWEEP", id, "Money back from Plaid", "1015", "1030", -amount);
    books = { ...books, sweeps: [...books.sweeps, { id, on: TODAY, amount: cents(amount), entryId }] };
    show(`bank-${id}`, -amount, `PLAID ${id.slice(0, 8)} CCD`);
  };
  /** What Plaid did with each bill of a payment, as the server writes it down. */
  const throughPlaid = (runId: string, became: readonly PaymentItem["status"][]): void => {
    run({ type: "release_payments", runId, revision: 1 });
    const released = books.paymentRuns.find(({ id }) => id === runId);
    if (!released) throw new Error("This payment is missing");
    const items = released.items.map((item, index): PaymentItem => {
      const status = became[index] ?? "OPEN";
      if (status === "OPEN") return item;
      if (status === "REFUSED") return { ...item, status, reason: "Plaid did not allow this payment." };
      const paid = payItem(books, released, item, TODAY, { actorId: "elena", now: NOW });
      if (!paid.ok) throw new Error(paid.error.message);
      books = paid.value.books;
      if (status === "PAID") return paid.value.item;
      posted("BILL_PAYMENT", item.billId, "A payment came back", "2010", "1015", item.amount);
      books = {
        ...books,
        bills: books.bills.map((bill) => (bill.id === item.billId ? { ...bill, paid: cents(bill.paid - item.amount), revision: bill.revision + 1 } : bill)),
        billPayments: books.billPayments.map((payment) => (payment.id === paid.value.item.paymentId ? { ...payment, returnedOn: TODAY } : payment)),
      };
      return { ...paid.value.item, status, reason: "No account with this number" };
    });
    const isOpen = items.some(({ status }) => status === "OPEN");
    books = saveRun(books, { ...released, items, revision: 3, ...(isOpen ? {} : { status: "SENT", sentOn: TODAY }) });
  };

  books = { ...books, ways: ["FILE", "PLAID"] };
  // Somebody typed one of the bills that wait.
  books = { ...books, proposals: books.proposals.map((proposal) => (proposal.id === "p-tidewater" ? { ...proposal, typed: true, bankLast4: "" } : proposal)) };
  // Low enough that a few bills together need two people.
  run({ type: "change_policy", changes: { dualApprovalAbove: cents(1_500_00) } });
  prepare("run-earlier", [["cascadia", 101_00], ["tidewater", 102_00]]);
  show("bank-earlier", -send("run-earlier"), "ACH ORIGINATION 1");
  const line = books.bankLines.at(-1);
  const suggested = line && suggestMatch(books, line);
  if (!suggested) throw new Error("The bank line has no match");
  run({ type: "match_bank_line", lineId: line.id, revision: 1, match: suggested.match });
  show("bank-back", 101_00, "RETURN SETTLE R03");

  prepare("run-several", [["cascadia", 55_01], ["saltbox", 60_02]]);
  show("bank-several", -send("run-several"), "ACH ORIGINATION 2");
  prepare("run-one", [["saltbox", 77_00]]);
  show("bank-one", -send("run-one"), "ACH ORIGINATION 3");

  sweep("1a2b3c4d-to-plaid", 300_00);
  sweep("5e6f7a8b-to-plaid", 55_01);
  sweep("9c0d1e2f-to-bank", -20_00);
  prepare("run-came-back", [["cascadia", 30_00], ["saltbox", 31_00], ["loom", 5_00]], "PLAID");
  throughPlaid("run-came-back", ["PAID", "RETURNED", "REFUSED"]);
  prepare("run-half", [["cascadia", 12_00], ["saltbox", 13_00]], "PLAID");
  throughPlaid("run-half", ["PAID", "OPEN"]);

  prepare("run-released", [["loom", 50_00]]);
  run({ type: "release_payments", runId: "run-released", revision: 1 });
  prepare("run-waiting", [["brightline"], ["tidewater", 40_00]]);
  // One person agreed, and another has to.
  prepare("run-agreed", [["cascadia", 1_600_00]]);
  run({ type: "release_payments", runId: "run-agreed", revision: 1 });
  return books;
}
