import { type AccountCode, findAccount, isNeeded, isOwnAccount } from "@/ledger/accounts";
import { type BankMatch, clearingItems, sizeOf } from "@/ledger/bank";
import { type Books, amountDue, isCredit } from "@/ledger/books";
import type { Command } from "@/ledger/commands";
import { openRequests } from "@/ledger/deposit-requests";
import { type Deposit, depositLeft, openDeposits } from "@/ledger/deposits";
import { type Invoice, type InvoiceTerms, invoiceDue } from "@/ledger/invoices";
import { suggestMatch } from "@/ledger/matching";
import { type Cents, cents } from "@/ledger/money";
import type { Part } from "@/ledger/splitting";
import type { RepeatingInvoice } from "@/ledger/repeating";
import { type VendorCredit, creditLeft, openCredits } from "@/ledger/vendor-credits";
import { TODAY } from "./clock";

/** Small and repeatable (mulberry32). */
function randomFrom(seed: number): () => number {
  let state = seed;
  return () => {
    state = (state + 0x6d2b79f5) | 0;
    let mixed = Math.imul(state ^ (state >>> 15), 1 | state);
    mixed = (mixed + Math.imul(mixed ^ (mixed >>> 7), 61 | mixed)) ^ mixed;
    return ((mixed ^ (mixed >>> 14)) >>> 0) / 4_294_967_296;
  };
}

/** Thinks of things to do to some books, sensible and not. For tests: the same seed always has the same ideas. */
export class Walker {
  private readonly random: () => number;
  private drafts = 0;
  private asked = 0;

  constructor(seed: number) {
    this.random = randomFrom(seed);
  }

  /** Now and then one the company added or retired, when there is any. */
  private account<T extends AccountCode>(books: Books, usual: readonly T[]): AccountCode {
    const added = books.accounts.map(({ code }) => code).filter(isOwnAccount);
    const retired = books.accounts.filter((account) => account.retired).map(({ code }) => code);
    if (retired.length > 0 && this.chance(0.15)) return this.pick(retired);
    return added.length > 0 && this.chance(0.35) ? this.pick(added) : this.pick(usual);
  }

  protected chance = (of: number): boolean => this.random() < of;

  protected pick<T>(items: readonly T[]): T {
    const item = items[Math.floor(this.random() * items.length)];
    if (item === undefined) throw new Error("Nothing to pick from");
    return item;
  }

  /** Mostly the current revision, now and then an old one. */
  protected revision = (thing: { readonly revision: number }): number => (this.chance(0.05) ? thing.revision + 1 : thing.revision);

  protected amountUpTo = (most: number): number => (this.chance(0.4) ? most : Math.floor(this.random() * most * 1.1));

  protected terms(books: Books): InvoiceTerms {
    return {
      customerId: this.chance(0.04) ? "nobody" : this.pick(books.customers).id,
      issueDate: this.pick(["2026-12-10", TODAY, TODAY, "2026-11-20", "2026-12-28"] as const),
      dueDate: this.pick(["2026-12-20", "2027-01-23", "2027-01-23", "2026-12-01"] as const),
      items: Array.from({ length: Math.floor(this.random() * 4) }, () => ({
        description: this.pick(["Whole bean, 5 lb", " Grinder service ", "Cold brew kegs", "  "]),
        quantity: this.pick([1, 3, 12, 40, 0]),
        unitPrice: cents(this.pick([1, 333, 1_850, 24_999, 9_999_999_999])),
        ...(this.chance(0.3) ? { account: this.account(books, ["4010", "4010", "4020"]) } : {}),
      })),
      taxBps: this.pick([0, books.policy.salesTaxBps, books.policy.salesTaxBps, 1]),
    };
  }

  private split(books: Books, amount: Cents): readonly Part[] {
    const first = Math.floor(amount * this.pick([0.25, 0.5, 0.5, 1]));
    const [one, other] = [this.account(books, ["5010", "5050", "1510"]), this.account(books, ["5050", "5090", "5090", "2010"])];
    return [{ account: one, amount: cents(first) }, { account: other, amount: cents(amount - first + this.pick([0, 0, 0, 0, 1])) }];
  }

  protected onProposal(books: Books): Command {
    const pending = books.proposals.filter((proposal) => proposal.status === "PENDING");
    // There are few credits, so chance alone would hardly ever find one.
    const credits = pending.filter(isCredit);
    const proposal = this.pick(credits.length > 0 && this.chance(0.25) ? credits : pending.length > 0 && this.chance(0.75) ? pending : books.proposals);
    const revision = this.revision(proposal);
    const proposalId = this.chance(0.02) ? "gone" : proposal.id;
    const roll = this.random();
    if (roll < 0.15) return { type: "reject", proposalId, revision, reason: this.pick(["Wrong company", "  Not ours ", " "]) };
    if (roll < 0.35) return { type: "undo", proposalId, revision };
    const amount = cents(this.pick([proposal.amount, 0, 12_345, 5_000_01, 9_950_00]));
    const terms = this.chance(0.4)
      ? {
          amount,
          ...(this.chance(0.65) ? { split: this.split(books, amount) } : {}),
          account: this.account(books, [proposal.account, proposal.account, "5010", "1040", "2010"]),
          postingDate: this.pick([proposal.postingDate, TODAY, "2026-12-03", "2026-11-03", "2026-12-25"] as const),
          dueDate: proposal.dueDate,
        }
      : undefined;
    return { type: "approve", proposalId, revision, ...(terms ? { terms } : {}), ...(this.chance(0.4) ? { bankVerified: true } : {}) };
  }

  private onInvoice(books: Books): Command {
    if (this.chance(0.25)) {
      this.drafts += 1;
      const type = this.pick(["save_invoice", "finalize_invoice"] as const);
      return { type, invoiceId: `walk-${this.drafts}`, revision: 0, terms: this.terms(books) };
    }
    const invoice: Invoice = this.pick(books.invoices);
    const on = { invoiceId: invoice.id, revision: this.revision(invoice) };
    const due = Math.max(invoiceDue(invoice), 1);
    switch (this.pick(["save", "finalize", "pay", "pay", "take_back", "credit", "credit", "void", "write_off"] as const)) {
      case "save":
        return { type: "save_invoice", ...on, terms: this.terms(books) };
      case "finalize":
        return { type: "finalize_invoice", ...on, terms: this.chance(0.5) ? termsOf(invoice) : this.terms(books) };
      case "pay":
        return { type: "record_payment", ...on, amount: cents(this.amountUpTo(due)), on: this.pick([TODAY, TODAY, "2026-12-15", "2026-11-28", "2026-12-26"] as const) };
      case "take_back": {
        // The same goes for a payment the bank does not have yet.
        const waiting = books.invoices.find(({ payments }) => payments.some((payment) => !payment.bankLineId));
        const target = waiting && this.chance(0.5) ? waiting : invoice;
        return { type: "reverse_payment", invoiceId: target.id, revision: this.revision(target), paymentId: target.payments.at(-1)?.id ?? "none" };
      }
      case "credit":
        return { type: "credit_invoice", ...on, amount: cents(this.amountUpTo(due)), reason: this.pick(["Damaged in transit", " "]) };
      case "void":
        return { type: "void_invoice", ...on };
      case "write_off": {
        // Few invoices are late, so chance alone would hardly ever find one.
        const late = books.invoices.find((candidate) => candidate.dueDate < TODAY && invoiceDue(candidate) > 0);
        const target = late && this.chance(0.5) ? late : invoice;
        return { type: "write_off_invoice", invoiceId: target.id, revision: this.revision(target) };
      }
    }
  }

  private onBill(books: Books): Command {
    const owed = books.bills.filter((bill) => amountDue(bill) > 0);
    const bill = this.pick(owed.length > 0 && this.chance(0.6) ? owed : books.bills);
    const on = { billId: this.chance(0.02) ? "gone" : bill.id, revision: this.revision(bill) };
    const payment = books.billPayments.findLast((candidate) => candidate.billId === bill.id);
    if (payment && this.chance(0.6)) return { type: "reverse_bill_payment", ...on, paymentId: this.chance(0.05) ? "none" : payment.id };
    const amount = cents(this.amountUpTo(Math.max(amountDue(bill), 1)));
    return { type: "record_bill_payment", ...on, amount, on: this.pick([TODAY, TODAY, "2026-12-15", "2026-11-28", "2026-12-26", "2026-09-01"] as const) };
  }

  private onCredit(books: Books): Command {
    if (books.vendorCredits.length === 0 || this.chance(0.35)) return this.newCredit(books);
    const open = openCredits(books);
    const line = books.bankLines.find((one) => !one.match && one.amount > 0 && open.some((credit) => creditLeft(credit) >= sizeOf(one)));
    if (line && this.chance(0.25)) return { type: "match_bank_line", lineId: line.id, revision: this.revision(line), match: this.refund(books, line) };
    const credit = this.pick(open.length > 0 && this.chance(0.7) ? open : books.vendorCredits);
    const used = books.vendorCredits.filter(({ uses }) => uses.length > 0);
    if (this.chance(0.12)) return this.takeBack(books);
    if (used.length > 0 && this.chance(0.25)) {
      const { id, uses, ...rest } = this.pick(used);
      return { type: "take_back_credit_use", creditId: id, revision: this.revision(rest), useId: this.chance(0.05) ? "none" : this.pick(uses).id };
    }
    const owed = books.bills.filter((bill) => amountDue(bill) > 0 && bill.vendorId === credit.vendorId);
    const bill = this.pick(owed.length > 0 && this.chance(0.85) ? owed : books.bills);
    const most = Math.max(Math.min(creditLeft(credit), amountDue(bill)), 1);
    return { type: "use_vendor_credit", creditId: this.chance(0.02) ? "gone" : credit.id, revision: this.revision(credit), billId: bill.id, amount: cents(this.amountUpTo(this.chance(0.8) ? most : credit.amount)) };
  }

  /** What is settled is what the books must not lose, and what is gone must not be used. */
  private takeBack(books: Books): Command {
    const gone = books.vendorCredits.find(({ voided }) => voided);
    if (gone && this.chance(0.4)) return { type: "use_vendor_credit", creditId: gone.id, revision: gone.revision, billId: this.pick(books.bills).id, amount: cents(100) };
    const credits = books.vendorCredits.filter(({ uses, refunds }) => uses.length + refunds.length > 0);
    const paidOut = credits.find(({ uses, refunds }) => uses.length === 0 && refunds.length > 0);
    if (paidOut && this.chance(0.4)) return { type: "reverse", entryId: paidOut.entryId };
    const documents = [...credits, ...books.bills.filter(({ credited }) => credited)];
    return { type: "reverse", entryId: this.pick(documents.length > 0 && this.chance(0.8) ? documents : books.vendorCredits).entryId };
  }

  private newCredit(books: Books): Command {
    this.drafts += 1;
    const line = this.pick(books.bankLines);
    return {
      type: "record_vendor_credit", creditId: this.chance(0.03) ? "credit-1" : `vc-walk-${this.drafts}`, vendorId: this.chance(0.08) ? "nobody" : this.pick(books.vendors).id,
      number: this.pick([`CR-${this.drafts}`, `CR-${this.drafts}`, " cr-204 ", " "]), on: this.pick([TODAY, "2026-12-10", "2026-12-10", "2026-11-20", "2026-12-26"] as const),
      amount: cents(this.pick([12_500, 40_000, sizeOf(line), sizeOf(line), 1_100_000, 0])), account: this.account(books, ["5050", "5010", "1040", "2010"]),
      reason: this.pick(["Returned goods", " Billed\ttwice ", "Returned goods", " "]),
    };
  }

  private onBank(books: Books): Command {
    const line = this.pick(books.bankLines);
    const on = { lineId: this.chance(0.02) ? "gone" : line.id, revision: this.revision(line) };
    if (line.match ? this.chance(0.8) : this.chance(0.05)) return { type: "unmatch_bank_line", ...on };
    return { type: "match_bank_line", ...on, match: this.match(books, line) };
  }

  private match(books: Books, line: Books["bankLines"][number]): BankMatch {
    const suggested = suggestMatch(books, line);
    if (suggested && this.chance(0.5)) return suggested.match;
    const items = clearingItems(books);
    switch (this.pick(["clearing", "invoices", "bills", "account", "refunded"] as const)) {
      case "clearing":
        return { kind: "clearing", itemIds: Array.from({ length: Math.floor(this.random() * 3) }, () => this.pick(items).id), acceptFee: this.chance(0.5) };
      case "invoices": {
        const [first, second] = [this.pick(books.invoices), this.pick(books.invoices)];
        const amount = Math.min(sizeOf(line), Math.max(invoiceDue(first), 1));
        const rest = sizeOf(line) - amount;
        const one = [{ invoiceId: first.id, amount: cents(amount) }];
        return { kind: "invoices", allocations: rest > 0 && this.chance(0.7) ? [...one, { invoiceId: second.id, amount: cents(rest) }] : one };
      }
      case "bills": {
        const owed = books.bills.filter((bill) => amountDue(bill) > 0);
        const bill = this.pick(owed.length > 0 && this.chance(0.7) ? owed : books.bills);
        const amount = this.chance(0.5) ? sizeOf(line) : Math.min(sizeOf(line), Math.max(amountDue(bill), 1));
        return { kind: "bills", allocations: [{ billId: bill.id, amount: cents(amount) }] };
      }
      case "refunded":
        return this.refund(books, line);
      case "account":
        return { kind: "account", account: this.account(books, ["5100", "5020", "4010", "3010", "1020", "2010"]) };
    }
  }

  private refund(books: Books, line: Books["bankLines"][number]): BankMatch {
    const fitting: readonly VendorCredit[] = openCredits(books).filter((credit) => creditLeft(credit) >= sizeOf(line));
    const credit = this.pick(fitting.length > 0 ? fitting : books.vendorCredits);
    return { kind: "refunded", allocations: [{ creditId: credit.id, amount: cents(this.chance(0.85) ? sizeOf(line) : creditLeft(credit)) }] };
  }

  /** Money that is for no invoice, what it is used on, and all of that taken back. */
  protected onDeposit(books: Books): Command {
    if (this.chance(0.2)) return this.onRequest(books);
    const open = openDeposits(books);
    if (open.length === 0 || this.chance(0.2)) return this.keepDeposit(books);
    const roll = this.random();
    if (roll < 0.15) return this.payBack(books, open);
    if (roll < 0.4) return this.takeDepositBack(books);
    const deposit = this.pick(this.chance(0.9) ? open : books.deposits);
    const owing = books.invoices.filter((invoice) => invoice.customerId === deposit.customerId && invoiceDue(invoice) > 0).toSorted((a, b) => a.dueDate.localeCompare(b.dueDate));
    const invoice = owing[0] && this.chance(0.4) ? owing[0] : this.pick(owing.length > 0 && this.chance(0.9) ? owing : books.invoices);
    const most = Math.max(Math.min(depositLeft(deposit), invoiceDue(invoice)), 1);
    return { type: "use_deposit", depositId: this.chance(0.02) ? "gone" : deposit.id, revision: this.revision(deposit), invoiceId: this.chance(0.02) ? "gone" : invoice.id, amount: cents(this.amountUpTo(this.chance(0.8) ? most : deposit.amount)) };
  }

  /** For as much as the bank already shows, so that some of them are paid. */
  private onRequest(books: Books): Command {
    const open = openRequests(books);
    if (books.depositRequests.length > 0 && this.chance(open.length > 3 ? 0.6 : 0.2)) {
      const request = this.pick(open.length > 0 && this.chance(0.8) ? open : books.depositRequests);
      return { type: "withdraw_deposit_request", requestId: this.chance(0.05) ? "gone" : request.id, revision: this.chance(0.15) ? 9 : request.revision };
    }
    const waiting = books.bankLines.filter((line) => line.amount > 0 && !line.match);
    const line = this.pick(waiting.length > 0 ? waiting : books.bankLines);
    this.asked += 1;
    return {
      type: "request_deposit", requestId: this.chance(0.05) ? "asked-1" : `asked-${this.asked}`, customerId: this.chance(0.05) ? "nobody" : this.pick(books.customers).id,
      amount: cents(this.chance(0.05) ? 0 : sizeOf(line)), description: this.pick(["Roaster, half ahead", "  Ten  crates ", "Reserve the spring harvest", "Reserve the spring harvest", " "]),
      dueDate: this.pick(["2027-01-15", TODAY, "2027-02-28", "2026-12-23"] as const),
    };
  }

  private keepDeposit(books: Books): Command {
    const lines = books.bankLines.filter((one) => one.amount > 0);
    const waiting = lines.filter((one) => !one.match);
    const line = this.pick(waiting.length > 0 && this.chance(0.9) ? waiting : lines);
    const on = { lineId: line.id, revision: this.revision(line) };
    if (line.match) return { type: "unmatch_bank_line", ...on };
    const invoice = books.invoices.find((one) => invoiceDue(one) > 0 && invoiceDue(one) < sizeOf(line) && one.issueDate <= line.on);
    const paid = invoice && this.chance(0.5) ? [{ invoiceId: invoice.id, amount: invoiceDue(invoice) }] : [];
    const requests = openRequests(books);
    const request = requests.find(({ amount }) => amount === sizeOf(line));
    if (requests.length > 0 && this.chance(request ? 0.8 : 0.35)) {
      const wrong = request && this.chance(0.7) ? request : this.pick(requests);
      return {
        type: "match_bank_line", ...on,
        match: { kind: "invoices", allocations: [], deposit: { customerId: this.chance(0.8) ? wrong.customerId : this.pick(books.customers).id, amount: sizeOf(line), requestId: this.chance(0.9) ? wrong.id : this.pick(books.depositRequests).id } },
      };
    }
    const rest = sizeOf(line) - (paid[0]?.amount ?? 0);
    const customerId = this.chance(0.04) ? "nobody" : (invoice && this.chance(0.6) ? invoice : this.pick(books.customers.map(({ id }) => ({ customerId: id })))).customerId;
    return { type: "match_bank_line", ...on, match: { kind: "invoices", allocations: paid, deposit: { customerId, amount: cents(this.chance(0.95) ? rest : this.pick([0, rest - 1, rest + 1])) } } };
  }

  private payBack(books: Books, open: readonly Deposit[]): Command {
    const waiting = books.bankLines.filter((one) => !one.match);
    const leaving = waiting.filter((one) => one.amount < 0);
    const line = this.pick(leaving.length > 0 && this.chance(0.85) ? leaving : waiting.length > 0 ? waiting : books.bankLines);
    let left = sizeOf(line);
    const allocations = open.flatMap((deposit) => {
      const amount = cents(Math.min(left, depositLeft(deposit)));
      left = cents(left - amount);
      return amount > 0 ? [{ depositId: deposit.id, amount }] : [];
    });
    const [first] = allocations;
    const used = open.find(({ uses, on }) => uses.length > 0 && on <= line.on) ?? open.find(({ uses }) => uses.length > 0) ?? this.pick(open);
    const odd = first && this.chance(0.45) ? this.pick([[first, first], [{ depositId: used.id, amount: cents(depositLeft(used) + 1) }], [{ depositId: "gone", amount: sizeOf(line) }], []]) : allocations;
    return { type: "match_bank_line", lineId: line.id, revision: this.revision(line), match: { kind: "paid_back", allocations: odd } };
  }

  /** From the invoice, or with the bank line that brought it or paid it back. */
  private takeDepositBack(books: Books): Command {
    const used = books.deposits.filter(({ uses }) => uses.length > 0);
    const settled = books.deposits.filter(({ uses, refunds }) => uses.length + refunds.length > 0);
    if (settled.length > 0 && this.chance(0.45)) {
      const { lineId, refunds, uses } = this.pick(settled);
      const line = books.bankLines.find(({ id }) => id === (this.chance(0.5) ? refunds[0]?.lineId ?? lineId : lineId));
      const invoice = books.invoices.find(({ id }) => id === uses[0]?.invoiceId);
      if (invoice && this.chance(0.3)) return { type: invoice.dueDate < TODAY ? "write_off_invoice" : "void_invoice", invoiceId: invoice.id, revision: this.revision(invoice) };
      if (line) return { type: "unmatch_bank_line", lineId: line.id, revision: this.revision(line) };
    }
    const gone = books.deposits.filter(({ voided }) => voided);
    // Few are used on an invoice that is closed, so chance alone would hardly ever find one.
    const closed = used.filter(({ uses }) => books.invoices.some(({ id, state }) => state !== "ISSUED" && uses.at(-1)?.invoiceId === id));
    const deposit = this.pick(gone.length > 0 && this.chance(0.6) ? gone : closed.length > 0 ? closed : used.length > 0 ? used : books.deposits);
    return { type: "take_back_deposit_use", depositId: deposit.id, revision: this.revision(deposit), useId: this.chance(0.05) ? "none" : deposit.uses.at(-1)?.id ?? "none" };
  }

  protected onAccount(books: Books): Command {
    const added = books.accounts.filter(({ code }) => isOwnAccount(code));
    if (added.length === 0 || this.chance(0.3)) {
      const purpose = this.chance(0.4) ? this.pick(["LASTING", "LOAN"] as const) : undefined;
      return {
        type: "add_account", code: this.pick(["1530", "2510", "3030", "4030", "5110", "65001", "5010", "2300", "0510"]),
        name: this.pick(["Vans", "Owner's loan", "Second owner", "Repairs for others", " Sampling\tcosts ", "Software", " software ", "pay.evil.example"]), ...(purpose ? { purpose } : {}),
      };
    }
    const inUse = this.chance(0.4) ? books.proposals.find(({ status, account }) => status === "PENDING" && !isNeeded(account)) : undefined;
    const account = findAccount(books.accounts, inUse?.account ?? "") ?? this.pick(this.chance(0.6) ? added : books.accounts);
    if (inUse && this.chance(0.5)) return { type: "change_account", code: account.code, retired: true };
    if (this.chance(isOwnAccount(account.code) ? 0.5 : 0.2)) return { type: "remove_account", code: account.code };
    return { type: "change_account", code: account.code, ...(this.chance(0.4) ? { name: `${account.name} II` } : {}), ...(this.chance(0.6) ? { retired: this.chance(0.7) !== Boolean(account.retired) } : {}) };
  }

  next(books: Books): Command {
    const roll = this.random();
    if (roll < 0.3) return this.onProposal(books);
    if (roll < 0.32) return { type: "lock_month", start: this.pick(["2026-12-01", "2026-11-01", "2026-01-01"] as const) };
    if (roll < 0.33) return { type: "change_policy", changes: this.pick([{ autoLimit: cents(50_00) }, { minConfidence: 101 }, { autoLimit: cents(9_000_00), dualApprovalAbove: cents(1_200_00) }, { dualApprovalAbove: cents(1_200_00), salesTaxBps: 725 }, { autoPost: false, autoMatch: true }] as const) };
    if (roll < 0.34) return { type: "add_customer", customer: { id: `c-new-${Math.floor(this.random() * 9)}`, name: this.pick(["Harbor Inn ", "Halcyon Hotel Group", "Mill Bakery", " ", "pay.evil.example"]), termsDays: this.pick([14, 30, 400]), ...(this.chance(0.5) ? { email: this.pick(["Pay@Harbor.example", "nobody"]) } : {}) } };
    if (roll < 0.35) return { type: "change_customer", customerId: this.chance(0.1) ? "c-0" : this.pick(books.customers).id, termsDays: this.pick([0, 45, 400]), ...(this.chance(0.6) ? { email: this.pick([" New@Pay.example", "nobody"]) } : {}), ...(this.chance(0.5) ? { address: this.pick([" 1 Mill Lane \n\n Salem,\u00a0OR ", "1\n2\n3\n4\n5\n6\n7", "Straße 5\r\nŁódź"]) } : {}) };
    if (roll < 0.36) return { type: "change_letterhead", changes: this.pick([{ color: "#1d4ed8" }, { color: "red" }, { address: "2 Quay\n Oslo " }, { address: "", instructions: "To account 12\n\n  Thank you " }, { instructions: "x".repeat(601) }]) };
    if (roll < 0.38) return { type: "reverse", entryId: this.chance(0.05) ? "je-0" : this.pick(this.chance(0.5) ? books.journal : books.journal.filter(({ source }) => source.type === "BILL" || source.type === "VENDOR_CREDIT")).id };
    if (roll < 0.45) return this.onBill(books);
    if (roll < 0.55) return this.onCredit(books);
    if (roll < 0.75) return this.onInvoice(books);
    if (roll < 0.8) return this.onAccount(books);
    return this.onBank(books);
  }

  actor = (): string => this.pick(["elena", "tom"]);
}

/** A company that keeps changing its list of accounts. */
export class AccountWalker extends Walker {
  override next(books: Books): Command {
    return this.chance(0.3) ? this.onAccount(books) : super.next(books);
  }

  /** Mostly the owner, because only they may. */
  override actor = (): string => (this.chance(0.85) ? "elena" : "tom");
}

/** A company with a low limit, where one person adds bills of several vendors and mostly approves them too. */
export class SpreadingWalker extends Walker {
  private begun = false;

  override next(books: Books): Command {
    if (!this.begun) {
      this.begun = true;
      return { type: "change_policy", changes: { dualApprovalAbove: cents(700_00) } };
    }
    return this.chance(0.5) ? this.onProposal(books) : super.next(books);
  }

  /** The first step takes an owner. */
  override actor = (): string => (!this.begun || this.chance(0.2) ? "elena" : "tom");
}

/** A company whose customers pay ahead. */
export class DepositWalker extends Walker {
  override next(books: Books): Command {
    return this.chance(0.55) ? this.onDeposit(books) : super.next(books);
  }

  override actor = (): string => (this.chance(0.7) ? "elena" : "tom");
}

/** A company that bills the same again and again. */
export class RepeatingWalker extends Walker {
  private set = 0;

  override next(books: Books): Command {
    if (this.chance(0.4)) return super.next(books);
    if (this.chance(0.12)) return { type: "change_customer", customerId: this.pick(books.customers).id, termsDays: 30, email: "pay@harbor.example" };
    if (this.chance(0.4) || books.repeating.length === 0) {
      this.set += 1;
      return this.save(books, `rep-${this.set}`, 0);
    }
    const paused = books.repeating.filter((one) => one.paused);
    const one = this.pick(paused.length > 0 && this.chance(0.5) ? paused : books.repeating);
    const on = { repeatingId: this.chance(0.04) ? "gone" : one.id, revision: this.revision(one) };
    const type = this.pick(["save", "save", "pause_repeating", "pause_repeating", one.paused ? "resume_repeating" : "stop_repeating", this.chance(0.5) ? "resume_repeating" : "stop_repeating"] as const);
    return type === "save" ? this.save(books, on.repeatingId, on.revision, one) : { type, ...on };
  }

  private save(books: Books, repeatingId: string, revision: number, before?: RepeatingInvoice): Command {
    const { items, taxBps, customerId } = this.terms(books);
    const firstDay = before && this.chance(0.5) ? before.firstDay : this.pick([TODAY, "2026-12-31", "2027-01-30", "2026-12-31", "2026-12-23", "2040-01-01"] as const);
    const lastDay = this.chance(0.35) ? this.pick(["2027-12-31", "2027-02-28", "2026-12-28", "2026-12-20"] as const) : undefined;
    const sound = items.filter(({ quantity, description }) => quantity > 0 && description.trim());
    return {
      type: "save_repeating", repeatingId, revision,
      terms: { customerId, items: this.chance(0.9) && sound.length > 0 ? sound : items, taxBps, every: this.pick(["WEEK", "MONTH", "MONTH", "QUARTER", "YEAR"] as const), firstDay, ...(lastDay ? { lastDay } : {}), sends: this.chance(0.5) },
    };
  }
}

/** A company that writes down more about its vendors. */
export class VendorWalker extends Walker {
  override next(books: Books): Command {
    return this.chance(0.45) ? this.onVendor(books) : super.next(books);
  }

  private onVendor(books: Books): Command {
    if (this.chance(0.35)) return this.onPayment(books);
    if (this.chance(0.25)) {
      const name = this.pick([" Meridian  Repair", "Fern & Field LLC", "FERN & FIELD", "Fern & Field, Inc.", "Loom", "pay.evil.example", " ", "Ada Quist"]);
      return { type: "add_vendor", vendor: { id: `v-new-${this.pick([1, 2, 3, 4, 5, 6])}`, name, ...this.contact() } };
    }
    const vendorId = this.chance(0.05) ? "v-0" : this.pick(books.vendors).id;
    if (this.chance(0.4)) return { type: "change_vendor", vendorId, ...this.contact() };
    const form = this.chance(0.8) ? this.pick(["SERVICES", "SERVICES", "RENT", "NONE"] as const) : undefined;
    return { type: "change_vendor_tax", vendorId, ...(form ? { form } : {}), ...(this.chance(0.6) ? { legalName: this.pick([" Ada\tQuist ", "Booking.com, Inc.", "x".repeat(201), " "]) } : {}) };
  }

  private contact() {
    return {
      ...(this.chance(0.6) ? { termsDays: this.pick([0, 14, 45, 45, 366]) } : {}),
      ...(this.chance(0.5) ? { email: this.pick([" Bills@Fern.example", "nobody", ""]) } : {}),
      ...(this.chance(0.5) ? { phone: this.pick([" +1 (503) 555-0142", "555 0142 ext 7", "call me", "5".repeat(41)]) } : {}),
      ...(this.chance(0.5) ? { address: this.pick([" 1 Mill Lane \n\n Salem,\u00a0OR ", "1\n2\n3\n4\n5\n6\n7"]) } : {}),
    };
  }

  private onPayment(books: Books): Command {
    const payment = this.pick(books.billPayments);
    return { type: "mark_card_payment", billId: this.chance(0.05) ? "bill-0" : payment.billId, paymentId: payment.id, byCard: this.chance(0.75) };
  }
}

const termsOf = ({ customerId, issueDate, dueDate, items, taxBps }: Invoice): InvoiceTerms => ({ customerId, issueDate, dueDate, items, taxBps });
