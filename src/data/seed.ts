import { SYSTEM_CHART } from "@/ledger/accounts";
import type { AccountCode } from "@/ledger/accounts";
import type { BankLine } from "@/ledger/bank";
import { suggestMatch } from "@/ledger/matching";
import type { Bill, Books, Person, Proposal, Vendor } from "@/ledger/books";
import { findById } from "@/ledger/books";
import { type Customer, type InvoiceItem, type InvoiceTerms, invoiceTotal } from "@/ledger/invoices";
import { type IsoDate, addDays } from "@/ledger/calendar";
import { type EntryDraft, type JournalLine, credit, debit, post } from "@/ledger/journal";
import { ZERO, add, cents, share, sumBy } from "@/ledger/money";
import { type Command, applyCommand, postBill } from "@/ledger/commands";
import type { RepeatingInvoice } from "@/ledger/repeating";
import type { Result } from "@/ledger/result";
import type { VendorAccount } from "@/ledger/vendor-accounts";
import { TODAY } from "./clock";

export const AGENT_ID = "agent-payables";
export const BANK_AGENT_ID = "agent-bank";
export const BILLING_AGENT_ID = "agent-billing";
export const PEOPLE = [
  { id: "elena", name: "Elena Ruiz", role: "Owner", kind: "human", access: "OWNER" },
  { id: "tom", name: "Tom Adeyemi", role: "Controller", kind: "human", access: "BOOKKEEPER" },
  { id: AGENT_ID, name: "Payables agent", role: "Reads bills", kind: "agent" },
  { id: BANK_AGENT_ID, name: "Bank agent", role: "Matches the bank", kind: "agent" },
  { id: BILLING_AGENT_ID, name: "Billing agent", role: "Drafts invoices", kind: "agent" },
] as const satisfies readonly Person[];

const VENDORS = [
  { id: "cascadia", name: "Cascadia Green Importers", bankLast4: "8810", bankChanges: [] },
  {
    id: "harbor", name: "Harbor Point Properties", bankLast4: "2207", bankChanges: [], termsDays: 5, email: "leases@harborpoint.example", phone: "+1 503 555 0110",
    address: "40 Pier Street, Suite 2\nPortland, OR 97209", taxForm: "RENT", legalName: "Harbor Point Properties, a partnership", taxNumberKind: "BUSINESS", taxNumberLast4: "4417",
  },
  { id: "northline", name: "Northline Power & Gas", bankLast4: "9034", bankChanges: [] },
  { id: "tidewater", name: "Tidewater Packaging", bankLast4: "5561", bankChanges: [] },
  { id: "loom", name: "Loom Hosting", bankLast4: "1178", bankChanges: [] },
  { id: "brightline", name: "Brightline Freight", bankLast4: "4402", bankChanges: [] },
  { id: "alder", name: "Alder & Moss LLP", bankLast4: "6390", bankChanges: [] },
  { id: "quill", name: "Quill Office Supply", bankLast4: "3725", bankChanges: [] },
  { id: "saltbox", name: "Saltbox Studio", bankLast4: "7016", bankChanges: [], email: "hello@saltbox.example", taxForm: "SERVICES", legalName: "Ada Quist" },
  { id: "vesper", name: "Vesper Roasting Equipment", bankLast4: "0483", bankChanges: [] },
  { id: "meridian", name: "Meridian Machine Works", bankLast4: "2951", bankChanges: [] },
] as const satisfies readonly Vendor[];

type VendorId = (typeof VENDORS)[number]["id"];

const enteredByTom = (vendorId: VendorId, day: IsoDate) => {
  const { name, bankLast4 } = VENDORS.find(({ id }) => id === vendorId) ?? VENDORS[0];
  return { id: `va-${vendorId}`, vendorId, holder: name, last4: bankLast4, kind: "CHECKING", business: true, enteredBy: "tom", enteredAt: `${day}T10:00:00Z` } as const;
};

/** One vendor still waits to be called, and a few have no bank details yet. */
const VENDOR_ACCOUNTS: readonly VendorAccount[] = [
  ...(["cascadia", "harbor", "northline", "tidewater", "loom", "brightline", "saltbox"] as const).map(
    (vendorId): VendorAccount => ({ ...enteredByTom(vendorId, "2026-10-01"), status: "CONFIRMED", confirmedBy: "elena", confirmedAt: "2026-10-01T15:30:00Z" }),
  ),
  { ...enteredByTom("alder", "2026-12-23"), status: "WAITING" },
];

const CUSTOMERS = [
  { id: "juniper", name: "Juniper Hotels", termsDays: 30, address: "Accounts payable\n1200 Harbor Avenue\nPortland, OR 97209" },
  { id: "parallel", name: "Parallel Cafe", termsDays: 30 },
  { id: "oakline", name: "Oakline Grocers", termsDays: 30 },
  { id: "bluebird", name: "Bluebird Market", termsDays: 14, address: "18 Orchard Street\nHood River, OR 97031" },
  { id: "halcyon", name: "Halcyon Offices", termsDays: 14 },
] as const satisfies readonly Customer[];

/** Drafts, because nothing is ever sent from here. */
const REPEATING = [
  {
    id: "repeat-parallel", customerId: "parallel", items: [{ description: "House blend, monthly delivery", quantity: 60, unitPrice: cents(1_450) }], taxBps: 0,
    every: "MONTH", firstDay: "2026-12-31", sends: false, nextOn: "2026-12-31", paused: false, stopped: false, preparedBy: "elena", revision: 1,
  },
] as const satisfies readonly RepeatingInvoice[];

type CustomerId = (typeof CUSTOMERS)[number]["id"];

const OPEN_WHILE_SEEDING = [{ start: "2026-09-01", end: "2026-12-31", status: "OPEN" }] as const;
const PERIODS = [
  { start: "2026-09-01", end: "2026-09-30", status: "LOCKED" },
  { start: "2026-10-01", end: "2026-10-31", status: "LOCKED" },
  { start: "2026-11-01", end: "2026-11-30", status: "LOCKED" },
  { start: "2026-12-01", end: "2026-12-31", status: "OPEN" },
] as const;

function must<T>(result: Result<T>): T {
  if (!result.ok) throw new Error(`The sample books are wrong: ${result.error.message}`);
  return result.value;
}

/** vendor, bill number, bill date, days to pay, amount, account, paid on (nothing: still open) */
type PastBill = readonly [VendorId, string, IsoDate, number, number, AccountCode, IsoDate?];

const PAST_BILLS: readonly PastBill[] = [
  ["harbor", "HP-1009", "2026-09-28", 5, 620000, "5020", "2026-10-01"],
  ["loom", "LH-55120", "2026-09-30", 14, 28900, "5010", "2026-10-09"],
  ["cascadia", "CG-3391", "2026-10-02", 30, 836000, "1040", "2026-10-29"],
  ["brightline", "BF-90112", "2026-10-05", 14, 63180, "5090", "2026-10-16"],
  ["tidewater", "TP-19877", "2026-10-07", 30, 226450, "5050", "2026-11-04"],
  ["northline", "804-1021", "2026-10-12", 21, 116230, "5060", "2026-10-30"],
  ["quill", "Q-7702", "2026-10-14", 30, 13415, "5050", "2026-11-10"],
  ["brightline", "BF-90388", "2026-10-19", 14, 64720, "5090", "2026-10-30"],
  ["alder", "2026-0917", "2026-10-26", 30, 150000, "5040", "2026-11-20"],
  ["harbor", "HP-1010", "2026-10-28", 5, 620000, "5020", "2026-11-02"],
  ["loom", "LH-56044", "2026-10-31", 14, 28900, "5010", "2026-11-10"],
  ["cascadia", "CG-3458", "2026-11-03", 30, 851200, "1040", "2026-12-01"],
  ["brightline", "BF-90741", "2026-11-04", 14, 65510, "5090", "2026-11-17"],
  ["tidewater", "TP-20102", "2026-11-06", 30, 231800, "5050", "2026-12-04"],
  ["quill", "Q-7815", "2026-11-11", 30, 14090, "5050", "2026-12-08"],
  ["northline", "804-1121", "2026-11-12", 21, 119875, "5060", "2026-12-02"],
  ["saltbox", "SB-212", "2026-11-13", 30, 95000, "5070", "2026-12-10"],
  ["brightline", "BF-91020", "2026-11-18", 14, 63940, "5090", "2026-12-01"],
  ["harbor", "HP-1011", "2026-11-28", 5, 620000, "5020", "2026-12-02"],
  ["loom", "LH-57003", "2026-11-30", 14, 28900, "5010", "2026-12-11"],
  ["cascadia", "CG-3527", "2026-12-02", 30, 844700, "1040"],
  ["brightline", "BF-91388", "2026-12-03", 14, 64285, "5090", "2026-12-16"],
  ["alder", "2026-1064", "2026-12-04", 14, 150000, "5040"],
  ["tidewater", "TP-20418", "2026-12-07", 30, 229600, "5050"],
  ["quill", "Q-7931", "2026-12-09", 30, 13760, "5050"],
  ["saltbox", "SB-219", "2026-12-08", 14, 110000, "5070"],
];

const REGISTER_SALES = [1184200, 1226750, 1159800, 1301400, 1278350, 1342900, 1296100, 1388450, 1417300, 1365200, 1452800, 1498600];
const SALES_TAX_BPS = 800;

type Items = readonly (readonly [description: string, quantity: number, unitPrice: number])[];

interface PastInvoice {
  readonly customer: CustomerId;
  readonly on: IsoDate;
  readonly items: Items;
  /** When it was paid and, if only partly, how much. */
  readonly paid?: { readonly on: IsoDate; readonly amount?: number; readonly unmatched?: true };
}

const PAST_INVOICES: readonly PastInvoice[] = [
  { customer: "juniper", on: "2026-10-06", items: [["House blend, 5 lb bag", 60, 6200], ["Decaf, 5 lb bag", 18, 6000]], paid: { on: "2026-10-28" } },
  { customer: "parallel", on: "2026-10-21", items: [["Espresso blend, 5 lb bag", 30, 6500], ["Paper filters, case", 5, 3900]], paid: { on: "2026-11-12" } },
  { customer: "juniper", on: "2026-11-05", items: [["House blend, 5 lb bag", 62, 6200], ["Decaf, 5 lb bag", 20, 6000]], paid: { on: "2026-11-27" } },
  { customer: "oakline", on: "2026-11-19", items: [["Retail bags, 12 oz", 600, 1230]], paid: { on: "2026-12-14" } },
  { customer: "bluebird", on: "2026-11-20", items: [["Retail bags, 12 oz", 160, 1230]] },
  { customer: "parallel", on: "2026-12-03", items: [["Espresso blend, 5 lb bag", 31, 6500], ["Paper filters, case", 5, 3900]] },
  { customer: "juniper", on: "2026-12-08", items: [["House blend, 5 lb bag", 64, 6200], ["Decaf, 5 lb bag", 20, 6000]] },
  { customer: "oakline", on: "2026-12-15", items: [["Holiday gift box", 240, 2850]], paid: { on: "2026-12-18", amount: 300000 } },
  { customer: "parallel", on: "2026-12-16", items: [["Cold brew concentrate, case", 24, 4200]] },
  { customer: "halcyon", on: "2026-12-17", items: [["Tasting for 30", 1, 45000]], paid: { on: "2026-12-21", unmatched: true } },
];

const DRAFTS: readonly { readonly id: string; readonly by: string; readonly customer: CustomerId; readonly items: Items; readonly note?: string }[] = [
  {
    id: "inv-halcyon", by: BILLING_AGENT_ID, customer: "halcyon",
    items: [["Office coffee plan, January", 1, 68000], ["Grinder rental, January", 2, 4500]],
    note: "Halcyon signed the monthly plan on December 21. This is the first month, priced from the signed order.",
  },
  { id: "inv-parallel", by: "tom", customer: "parallel", items: [["Espresso blend, 5 lb bag", 28, 6500]] },
];

/** Bill payments the bank has not taken yet. */
const UNCASHED: ReadonlySet<string> = new Set(["SB-212"]);

/** Lines no rule could settle alone, so a person has to look. */
const NEW_BANK_LINES: readonly (readonly [IsoDate, string, number])[] = [
  ["2026-12-21", "TRANSFER REF 88213", 64000],
  ["2026-12-22", "ACH PARALLEL CAFE INV 1006 1009", 347544],
  ["2026-12-23", "CARD PAYMENT HALCYON", 47190],
  ["2026-12-23", "WIRE IN OAKLINE GROCERS INV 1008", 430000],
  ["2026-12-23", "MONTHLY SERVICE FEE", -1800],
];

interface Step {
  readonly on: IsoDate;
  readonly run: (books: Books) => Books;
}

const at = (date: IsoDate, time = "10:00"): string => `${date}T${time}:00Z`;

const postStep = (draft: Omit<EntryDraft, "idempotencyKey">): Step => ({
  on: draft.postingDate,
  run: (books) => {
    const key = `${draft.source.type}-${draft.source.id}-${draft.description}`;
    const { ledger } = must(post(books, { ...draft, idempotencyKey: key }, at(draft.postingDate)));
    return { ...books, ...ledger };
  },
});

const entryStep = (on: IsoDate, type: EntryDraft["source"]["type"], id: string, description: string, lines: readonly JournalLine[]) =>
  postStep({ postingDate: on, source: { type, id }, description, lines, actorId: "tom" });

function arrive(books: Books, on: IsoDate, description: string, amount: number): { readonly books: Books; readonly line: BankLine } {
  const line: BankLine = { id: `line-${books.bankLines.length + 1}`, on, description, amount: cents(amount), revision: 1 };
  return { books: { ...books, bankLines: [...books.bankLines, line], bankBalance: add(books.bankBalance, line.amount) }, line };
}

/** A bank line that is matched the day it arrives: by the agent when only one answer fits, as it would be for real. */
const arriveAndMatch = (on: IsoDate, description: string, amount: number, account?: AccountCode): Step => ({
  on,
  run: (before) => {
    const { books, line } = arrive(before, on, description, amount);
    const suggestion = suggestMatch(books, line);
    const isAutomatic = suggestion?.isExact === true;
    const match = isAutomatic ? suggestion.match : account && ({ kind: "account", account } as const);
    if (!match) throw new Error(`The sample books cannot explain ${description} on ${on}`);
    const command: Command = { type: "match_bank_line", lineId: line.id, revision: 1, match };
    return must(applyCommand(books, command, { actorId: isAutomatic ? BANK_AGENT_ID : "tom", now: at(on) })).books;
  },
});

function billSteps([vendorId, number, billDate, days, amount, account, paidOn]: PastBill): readonly Step[] {
  const total = cents(amount);
  const id = `bill-${number}`;
  const name = findById<Vendor>(VENDORS, vendorId)?.name ?? vendorId;
  const arrival: Step = {
    on: billDate,
    run: (books) => {
      const draft: EntryDraft = {
        postingDate: billDate,
        source: { type: "BILL", id },
        description: `${name}, bill ${number}`,
        lines: [debit(account, total), credit("2010", total)],
        actorId: "tom",
        idempotencyKey: id,
      };
      const { ledger, entry } = must(post(books, draft, at(billDate)));
      const bill: Bill = {
        id, vendorId, number, billDate, dueDate: addDays(billDate, days), amount: total, paid: ZERO, account, voided: false, entryId: entry.id, revision: 1,
      };
      return { ...books, ...ledger, bills: [...books.bills, bill] };
    },
  };
  if (!paidOn) return [arrival];
  const payment: Step = {
    on: paidOn,
    run: (books) => {
      const key = `payment-${id}`;
      const draft: EntryDraft = {
        postingDate: paidOn, source: { type: "BILL_PAYMENT", id }, description: `Payment to ${name}, bill ${number}`,
        lines: [debit("2010", total), credit("2020", total)], actorId: "tom", idempotencyKey: key,
      };
      const { ledger, entry } = must(post(books, draft, at(paidOn)));
      return {
        ...books,
        ...ledger,
        bills: books.bills.map((bill) => (bill.id === id ? { ...bill, paid: total } : bill)),
        billPayments: [...books.billPayments, { id: key, billId: id, on: paidOn, amount: total, entryId: entry.id }],
      };
    },
  };
  if (UNCASHED.has(number)) return [arrival, payment];
  return [arrival, payment, arriveAndMatch(addDays(paidOn, 1), `${name.toUpperCase()} ${number}`, -amount)];
}

function salesSteps(): readonly Step[] {
  return REGISTER_SALES.flatMap((gross, week) => {
    const amount = cents(gross);
    const fee = share(amount, 26, 1000);
    const on = addDays("2026-10-02", week * 7);
    const id = `cards-${week + 1}`;
    const sale: Step = {
      on,
      run: (books) => {
        const draft: EntryDraft = {
          postingDate: on, source: { type: "CARD_SALES", id }, description: "Card sales for the week",
          lines: [debit("1030", amount), credit("4010", amount)], actorId: "tom", idempotencyKey: id,
        };
        const { ledger, entry } = must(post(books, draft, at(on)));
        return { ...books, ...ledger, cardBatches: [...books.cardBatches, { id, on, amount, fee, entryId: entry.id }] };
      },
    };
    return [sale, arriveAndMatch(addDays(on, 3), "CARD PROCESSOR PAYOUT", gross - fee)];
  });
}

const termsOf = (customer: CustomerId, on: IsoDate, items: Items): InvoiceTerms => ({
  customerId: customer,
  issueDate: on,
  dueDate: addDays(on, findById<Customer>(CUSTOMERS, customer)?.termsDays ?? 30),
  taxBps: SALES_TAX_BPS,
  items: items.map(([description, quantity, unitPrice]): InvoiceItem => ({ description, quantity, unitPrice: cents(unitPrice) })),
});

const commandStep = (on: IsoDate, command: Command, actorId = "tom"): Step => ({
  on,
  run: (books) => must(applyCommand(books, command, { actorId, now: at(on) })).books,
});

function invoiceSteps({ customer, on, items, paid }: PastInvoice): readonly Step[] {
  const invoiceId = `inv-${customer}-${on}`;
  const terms = termsOf(customer, on, items);
  const issue = commandStep(on, { type: "finalize_invoice", invoiceId, revision: 0, terms });
  if (!paid) return [issue];
  const amount = paid.amount === undefined ? invoiceTotal(terms) : cents(paid.amount);
  const payment = commandStep(paid.on, { type: "record_payment", invoiceId, revision: 1, amount, on: paid.on });
  if (paid.unmatched) return [issue, payment];
  const name = findById<Customer>(CUSTOMERS, customer)?.name ?? customer;
  return [issue, payment, arriveAndMatch(addDays(paid.on, 1), `ACH ${name.toUpperCase()}`, amount)];
}

function addDraft(books: Books, { id, by, customer, items, note }: (typeof DRAFTS)[number]): Books {
  const next = commandStep(TODAY, { type: "save_invoice", invoiceId: id, revision: 0, terms: termsOf(customer, TODAY, items) }, by).run(books);
  return note ? { ...next, invoices: next.invoices.map((invoice) => (invoice.id === id ? { ...invoice, note } : invoice)) } : next;
}

type Incoming = Pick<
  Proposal,
  "id" | "kind" | "billNumber" | "billDate" | "dueDate" | "account" | "summary" | "rationale" | "receivedAt" | "purchaseOrder" | "approvals" | "addedBy"
> & {
  readonly vendorId: VendorId;
  readonly lines: readonly (readonly [string, number])[];
  /** When the bill states a total its own lines do not add up to. */
  readonly statedTotal?: number;
  readonly postingDate?: IsoDate;
  readonly bankLast4?: string;
};

function proposalFrom(incoming: Incoming): Proposal {
  const { lines, statedTotal, postingDate, bankLast4, ...rest } = incoming;
  const items = lines.map(([description, amount]) => ({ description, amount: cents(amount) }));
  return {
    ...rest,
    amount: statedTotal === undefined ? sumBy(items, (item) => item.amount) : cents(statedTotal),
    postingDate: postingDate ?? TODAY,
    bankLast4: bankLast4 ?? findById<Vendor>(VENDORS, incoming.vendorId)?.bankLast4 ?? "",
    document: { name: `${incoming.billNumber}.pdf`, lines: items },
    status: "PENDING",
    revision: 1,
  };
}

const AUTOMATIC: readonly Incoming[] = [
  {
    id: "p-loom", vendorId: "loom", billNumber: "LH-57951", billDate: "2026-12-23", dueDate: "2027-01-06", account: "5010",
    summary: "Monthly hosting, same as every month", rationale: "Same amount and account as the last three bills.",
    receivedAt: "2026-12-24T06:02:00Z", lines: [["Hosting, January", 28900]], approvals: [],
  },
  {
    id: "p-brightline-auto", vendorId: "brightline", billNumber: "BF-91702", billDate: "2026-12-22", dueDate: "2027-01-05", account: "5090",
    summary: "Regular wholesale deliveries", rationale: "Within the usual range for two weeks of deliveries.",
    receivedAt: "2026-12-24T07:15:00Z", addedBy: "tom", lines: [["Deliveries, Dec 7 to 20", 58640], ["Fuel surcharge", 5470]], approvals: [],
  },
];

const PENDING: readonly Incoming[] = [
  {
    id: "p-tidewater-dup", vendorId: "tidewater", billNumber: "tp-20418", billDate: "2026-12-07", dueDate: "2027-01-06", account: "5050",
    summary: "Same number as a bill already in the books",
    rationale: "This came in as a scanned copy by email. The number, date and total match a bill recorded on December 7.",
    receivedAt: "2026-12-24T12:48:00Z", lines: [["Kraft bags, 12 oz", 164600], ["Valve labels", 65000]], approvals: [],
  },
  {
    id: "p-brightline-bank", vendorId: "brightline", billNumber: "BF-91766", billDate: "2026-12-23", dueDate: "2027-01-06", account: "5090",
    summary: "Asks for payment to a different bank account",
    rationale: "The bill looks normal, but the bank account is new. A changed account is a common sign of invoice fraud.",
    receivedAt: "2026-12-24T11:05:00Z", addedBy: "tom", bankLast4: "7731", lines: [["Deliveries, Dec 21 to 23", 60050], ["Fuel surcharge", 5470]], approvals: [],
  },
  {
    id: "p-alder-period", vendorId: "alder", billNumber: "2026-1031", billDate: "2026-11-28", dueDate: "2026-12-28", account: "5040",
    summary: "Dated in November, which is closed",
    rationale: "The bill arrived late. November is locked, so it needs a posting date in December.",
    receivedAt: "2026-12-23T16:30:00Z", postingDate: "2026-11-28", lines: [["Quarterly bookkeeping review", 150000]], approvals: [],
  },
  {
    id: "p-meridian", vendorId: "meridian", billNumber: "3307", billDate: "2026-12-22", dueDate: "2027-01-21", account: "5080",
    summary: "First bill from this vendor",
    rationale: "The bill describes a burner repair on the 15 kg roaster, so I chose Repairs & Maintenance.",
    receivedAt: "2026-12-24T13:42:00Z", lines: [["Burner assembly", 78450], ["Labor, 4 hours", 50000]], approvals: [],
  },
  {
    id: "p-northline", vendorId: "northline", billNumber: "804-1221", billDate: "2026-12-21", dueDate: "2027-01-11", account: "5060",
    summary: "About 40% above the usual bill",
    rationale: "Gas use rose from 610 to 1,020 therms. The rate did not change.",
    receivedAt: "2026-12-24T09:20:00Z", lines: [["Gas, 1,020 therms", 121400], ["Electricity, 1,930 kWh", 42818]], approvals: [],
  },
  {
    id: "p-vesper", vendorId: "vesper", billNumber: "VR-2208", billDate: "2026-12-18", dueDate: "2027-01-17", account: "1510",
    purchaseOrder: { number: "PO-118", amount: cents(1840000) },
    summary: "Sample roaster, matches PO-118",
    rationale: "The total matches the purchase order. It will last several years, so I recorded it as equipment, not an expense.",
    receivedAt: "2026-12-23T10:12:00Z", lines: [["Sample roaster, 3 barrel", 1715000], ["Delivery and setup", 125000]],
    approvals: [{ by: "tom", at: "2026-12-23T15:40:00Z" }],
  },
  {
    id: "p-cascadia", vendorId: "cascadia", billNumber: "CG-3590", billDate: "2026-12-22", dueDate: "2027-01-21", account: "1040",
    purchaseOrder: { number: "PO-121", amount: cents(1265000) },
    summary: "Larger holiday order, matches PO-121",
    rationale: "Bigger than usual, but it matches the purchase order for the January restock.",
    receivedAt: "2026-12-23T09:30:00Z", lines: [["Ethiopia Guji, 20 bags", 742000], ["Colombia Huila, 16 bags", 523000]], approvals: [],
  },
  {
    id: "p-cascadia-credit", kind: "CREDIT", vendorId: "cascadia", billNumber: "CM-412", billDate: "2026-12-21", dueDate: "2026-12-21", account: "1040",
    summary: "Two bags arrived wet", rationale: "This gives money back for two bags of the November delivery. It takes 742.00 off what you owe them.",
    receivedAt: "2026-12-22T15:20:00Z", bankLast4: "", lines: [["Ethiopia Guji, 2 bags returned", 74200]], approvals: [],
  },
  {
    id: "p-tidewater", vendorId: "tidewater", billNumber: "TP-20655", billDate: "2026-12-21", dueDate: "2027-01-20", account: "5050",
    summary: "Regular order, above the automatic limit",
    rationale: "Everything matches earlier orders. It only needs you because it is over 1,000.00.",
    receivedAt: "2026-12-22T14:05:00Z", lines: [["Kraft bags, 12 oz", 166000], ["Valve labels", 65250]], approvals: [],
  },
  {
    id: "p-quill", vendorId: "quill", billNumber: "Q-8010", billDate: "2026-12-19", dueDate: "2027-01-18", account: "5050",
    summary: "The lines do not add up to the total",
    rationale: "The bill says 151.40, but its lines add up to 142.40. Two digits may be swapped.",
    receivedAt: "2026-12-22T08:50:00Z", addedBy: "tom", bankLast4: "", statedTotal: 15140, lines: [["Receipt rolls", 8640], ["Shipping labels", 5600]], approvals: [],
  },
];

function applyAutomatically(books: Books, incoming: Incoming): Books {
  const proposal = proposalFrom(incoming);
  const { books: next, bill } = must(postBill(books, proposal, { actorId: AGENT_ID, now: incoming.receivedAt }));
  const applied: Proposal = { ...proposal, status: "AUTO_APPLIED", decidedAt: incoming.receivedAt, billId: bill.id };
  return { ...next, proposals: [...next.proposals, applied] };
}

const TYPED_CREDIT = commandStep("2026-12-16", {
  type: "record_vendor_credit", creditId: "vc-tidewater", vendorId: "tidewater", number: "CR-204", on: "2026-12-16", amount: cents(18650), account: "5050",
  reason: "A carton of valve labels was misprinted",
});

export function sampleBooks(): Books {
  const empty: Books = {
    company: "Fernhill Coffee",
    accounts: SYSTEM_CHART,
    people: PEOPLE,
    vendors: VENDORS,
    vendorAccounts: VENDOR_ACCOUNTS,
    periods: OPEN_WHILE_SEEDING,
    policy: { autoLimit: cents(100000), minConfidence: 90, dualApprovalAbove: cents(1000000), salesTaxBps: SALES_TAX_BPS, autoPost: true, autoMatch: true, sendReminders: false },
    letterhead: {
      color: "#0f766e",
      address: "410 Fern Street\nPortland, OR 97214",
      instructions: "Pay by bank transfer to Fernhill Coffee.\nPlease write the invoice number on your payment.",
    },
    documents: [],
    journal: [],
    balances: {},
    lastEntry: 0,
    bills: [],
    proposals: [],
    customers: CUSTOMERS,
    invoices: [],
    lastInvoice: 0,
    bankBalance: cents(4825000),
    bankLines: [],
    cardBatches: [],
    billPayments: [],
    sweeps: [],
    ways: ["FILE"],
    paymentRuns: [],
    lastRun: 0,
    payouts: [],
    movements: [],
    vendorCredits: [],
    deposits: [],
    depositRequests: [],
    lastRequest: 0,
    repeating: REPEATING,
  };
  const opening = entryStep("2026-09-25", "OPENING", "opening", "Opening balances", [
    debit("1010", cents(4825000)),
    debit("1040", cents(1260000)),
    debit("1510", cents(3400000)),
    credit("1025", cents(300000)),
    credit("3010", cents(9185000)),
  ]);
  const fees = ["2026-10-23", "2026-11-23"] as const;
  const history = [opening, ...fees.map((on) => arriveAndMatch(on, "MONTHLY SERVICE FEE", -1800, "5100")), ...salesSteps(), ...PAST_INVOICES.flatMap(invoiceSteps), ...PAST_BILLS.flatMap(billSteps), TYPED_CREDIT]
    .filter((step) => step.on <= TODAY)
    .sort((a, b) => a.on.localeCompare(b.on));
  const lived = history.reduce((books, step) => step.run(books), empty);
  const automated = AUTOMATIC.reduce(applyAutomatically, lived);
  const drafted = DRAFTS.reduce(addDraft, automated);
  const waiting = NEW_BANK_LINES.reduce((books, [on, description, amount]) => arrive(books, on, description, amount).books, drafted);
  return { ...waiting, periods: PERIODS, proposals: [...drafted.proposals, ...PENDING.map(proposalFrom)] };
}
