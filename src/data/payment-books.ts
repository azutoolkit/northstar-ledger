import { type Books, amountDue } from "@/ledger/books";
import { type Command, applyCommand } from "@/ledger/commands";
import { suggestMatch } from "@/ledger/matching";
import { type Cents, cents, sumBy } from "@/ledger/money";
import { totalOf } from "@/ledger/payment-runs";
import { payableAccount } from "@/ledger/vendor-accounts";
import { NOW, TODAY } from "./clock";
import { sampleBooks } from "./seed";

/** Bills that can be paid from here, oldest first. */
export const payableBills = (books: Books) =>
  books.bills.filter((bill) => amountDue(bill) > 0 && bill.billDate <= TODAY && payableAccount(books, bill.vendorId));

/**
 * The sample company in the middle of paying its vendors: one payment waits to be released, one was released, and two went to
 * the bank, which shows both. One of those payments came back since. For tests.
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
  const prepare = (runId: string, parts: readonly (readonly [vendorId: string, amount?: number])[]): void => {
    const payments = parts.map(([vendorId, amount]) => {
      const bill = payableBills(books).find((candidate) => candidate.vendorId === vendorId);
      if (!bill) throw new Error(`The sample owes ${vendorId} nothing`);
      return { billId: bill.id, revision: bill.revision, amount: cents(amount ?? amountDue(bill)) };
    });
    run({ type: "prepare_payments", runId, way: "FILE", payments });
  };
  const send = (runId: string): Cents => {
    run({ type: "release_payments", runId, revision: 1 });
    run({ type: "confirm_file", runId, revision: 2, on: TODAY });
    return sumBy(books.paymentRuns.filter(({ id }) => id === runId), totalOf);
  };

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

  prepare("run-released", [["loom", 50_00]]);
  run({ type: "release_payments", runId: "run-released", revision: 1 });
  prepare("run-waiting", [["brightline"], ["tidewater", 40_00]]);
  return books;
}
