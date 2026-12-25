import { cashBalance, moneyAtPlaid, netOf, waitingItems } from "./bank";
import { type Books, amountDue, isCredit, vendorName, customerName } from "./books";
import { type IsoDate, addDays, daysBetween } from "./calendar";
import { invoiceDue } from "./invoices";
import { comingFromServices } from "./payouts";
import { type Cents, ZERO, add, subtract, sumBy } from "./money";

/** Money that will come in, above zero, or go out, below it. */
export interface Movement {
  readonly id: string;
  readonly name: string;
  readonly on: IsoDate;
  readonly amount: Cents;
}

export interface CashOnDay {
  readonly on: IsoDate;
  /** At the end of the day. */
  readonly balance: Cents;
  readonly movements: readonly Movement[];
}

export interface CashAhead {
  /** Today first. */
  readonly days: readonly CashOnDay[];
  readonly last: CashOnDay;
  readonly lowest: CashOnDay;
  /** Invoices already late. Nobody can say when they will be paid, so they are not counted. */
  readonly late: Cents;
  /** Bills nobody has decided on. They are not counted either. */
  readonly undecided: Cents;
}

const DAYS = 30;

/**
 * What the cash comes to if everybody pays on the day it is due. It starts from the cash in the books, what lies at Plaid
 * and what is on its way to or from the bank. Bills already late are taken as paid today, so it errs on the low side.
 */
export function cashAhead(books: Books, today: IsoDate): CashAhead {
  const onTheWay = sumBy(waitingItems(books), (item) => (item.side === "in" ? netOf(item) : subtract(ZERO, netOf(item))));
  const invoices = books.invoices.filter((invoice) => invoiceDue(invoice) > 0);
  const movements: readonly Movement[] = [
    ...invoices.filter(({ dueDate }) => dueDate >= today).map((invoice) => ({ id: invoice.id, name: customerName(books, invoice.customerId), on: invoice.dueDate, amount: invoiceDue(invoice) })),
    ...books.bills.filter((bill) => amountDue(bill) > 0).map((bill) => ({
      id: bill.id, name: vendorName(books, bill.vendorId), on: bill.dueDate < today ? today : bill.dueDate, amount: subtract(ZERO, amountDue(bill)),
    })),
  ];
  const byDay = Map.groupBy(movements, ({ on }) => on);
  const after = (balance: Cents, on: IsoDate): CashOnDay => {
    const moved = byDay.get(on) ?? [];
    return { on, balance: add(balance, sumBy(moved, ({ amount }) => amount)), movements: moved };
  };
  let last = after(add(add(add(cashBalance(books), moneyAtPlaid(books)), onTheWay), comingFromServices(books)), today);
  const days = [last];
  for (let index = 1; index <= DAYS; index++) {
    last = after(last.balance, addDays(today, index));
    days.push(last);
  }
  return {
    days,
    last,
    lowest: days.reduce((low, day) => (day.balance < low.balance ? day : low)),
    late: sumBy(invoices.filter(({ dueDate }) => daysBetween(dueDate, today) > 0), invoiceDue),
    undecided: sumBy(books.proposals.filter((proposal) => proposal.status === "PENDING" && !isCredit(proposal)), ({ amount }) => amount),
  };
}
