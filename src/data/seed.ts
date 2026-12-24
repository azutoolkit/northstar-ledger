import type { AccountCode } from "@/ledger/accounts";
import type { Bill, Books, Person, Proposal, Vendor } from "@/ledger/books";
import { findById } from "@/ledger/books";
import { type IsoDate, addDays } from "@/ledger/calendar";
import { type EntryDraft, type JournalLine, credit, debit, post } from "@/ledger/journal";
import { ZERO, cents, sumBy } from "@/ledger/money";
import { postBill } from "@/ledger/commands";
import type { Result } from "@/ledger/result";

/** The sample company lives on this day, so its ages and due dates read the same whenever it is opened. */
export const NOW = "2026-12-24T14:20:00Z";
export const TODAY: IsoDate = "2026-12-24";

export const AGENT_ID = "agent-payables";
export const PEOPLE = [
  { id: "elena", name: "Elena Ruiz", role: "Owner", kind: "human" },
  { id: "tom", name: "Tom Adeyemi", role: "Controller", kind: "human" },
  { id: AGENT_ID, name: "Payables agent", role: "Reads bills", kind: "agent" },
] as const satisfies readonly Person[];

const VENDORS = [
  { id: "cascadia", name: "Cascadia Green Importers", bankLast4: "8810" },
  { id: "harbor", name: "Harbor Point Properties", bankLast4: "2207" },
  { id: "northline", name: "Northline Power & Gas", bankLast4: "9034" },
  { id: "tidewater", name: "Tidewater Packaging", bankLast4: "5561" },
  { id: "loom", name: "Loom Hosting", bankLast4: "1178" },
  { id: "brightline", name: "Brightline Freight", bankLast4: "4402" },
  { id: "alder", name: "Alder & Moss LLP", bankLast4: "6390" },
  { id: "quill", name: "Quill Office Supply", bankLast4: "3725" },
  { id: "saltbox", name: "Saltbox Studio", bankLast4: "7016" },
  { id: "vesper", name: "Vesper Roasting Equipment", bankLast4: "0483" },
  { id: "meridian", name: "Meridian Machine Works", bankLast4: "2951" },
] as const satisfies readonly Vendor[];

type VendorId = (typeof VENDORS)[number]["id"];

const OPEN_WHILE_SEEDING = [{ start: "2026-09-01", end: "2026-12-31", status: "OPEN" }] as const;
const PERIODS = [
  { start: "2026-09-01", end: "2026-11-30", status: "LOCKED" },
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
const WHOLESALE: readonly (readonly [string, IsoDate, number, IsoDate?])[] = [
  ["Juniper Hotels, invoice 1041", "2026-10-06", 486000, "2026-10-28"],
  ["Parallel Cafe, invoice 1042", "2026-10-21", 214500, "2026-11-12"],
  ["Juniper Hotels, invoice 1043", "2026-11-05", 502300, "2026-11-27"],
  ["Oakline Grocers, invoice 1044", "2026-11-19", 738000, "2026-12-14"],
  ["Parallel Cafe, invoice 1045", "2026-12-03", 221750],
  ["Juniper Hotels, invoice 1046", "2026-12-08", 517400],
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
    const { journal } = must(post(books.journal, books.periods, { ...draft, idempotencyKey: key }, at(draft.postingDate)));
    return { ...books, journal };
  },
});

const entryStep = (on: IsoDate, type: EntryDraft["source"]["type"], id: string, description: string, lines: readonly JournalLine[]) =>
  postStep({ postingDate: on, source: { type, id }, description, lines, actorId: "tom" });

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
      const { journal, entry } = must(post(books.journal, books.periods, draft, at(billDate)));
      const bill: Bill = {
        id, vendorId, number, billDate, dueDate: addDays(billDate, days), amount: total, paid: ZERO, account, voided: false, entryId: entry.id,
      };
      return { ...books, journal, bills: [...books.bills, bill] };
    },
  };
  if (!paidOn) return [arrival];
  const started = entryStep(paidOn, "BILL_PAYMENT", id, `Payment to ${name}, bill ${number}`, [debit("2010", total), credit("2020", total)]);
  const payment: Step = {
    on: paidOn,
    run: (books) => ({
      ...started.run(books),
      bills: books.bills.map((bill) => (bill.id === id ? { ...bill, paid: total } : bill)),
    }),
  };
  const settled = entryStep(addDays(paidOn, 1), "BILL_PAYMENT", id, `Payment settled, ${name}`, [debit("2020", total), credit("1010", total)]);
  return [arrival, payment, settled];
}

function salesSteps(): readonly Step[] {
  return REGISTER_SALES.map((gross, week) => {
    const fees = cents(Math.round(gross * 0.026));
    const day = addDays("2026-10-02", week * 7);
    return entryStep(day, "PAYOUT", `week-${week + 1}`, "Card sales for the week", [
      debit("1010", cents(gross - fees)),
      debit("5030", fees),
      credit("4010", cents(gross)),
    ]);
  });
}

function wholesaleSteps(): readonly Step[] {
  return WHOLESALE.flatMap(([label, on, net, paidOn]) => {
    const tax = cents(Math.round(net * 0.08));
    const gross = cents(net + tax);
    const invoice = entryStep(on, "INVOICE", label, label, [debit("1020", gross), credit("4010", cents(net)), credit("2100", tax)]);
    if (!paidOn) return [invoice];
    return [invoice, entryStep(paidOn, "CUSTOMER_PAYMENT", label, `Payment for ${label}`, [debit("1010", gross), credit("1020", gross)])];
  });
}

type Incoming = Pick<
  Proposal,
  "id" | "billNumber" | "billDate" | "dueDate" | "account" | "summary" | "rationale" | "receivedAt" | "purchaseOrder" | "approvals"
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
    receivedAt: "2026-12-24T07:15:00Z", lines: [["Deliveries, Dec 7 to 20", 58640], ["Fuel surcharge", 5470]], approvals: [],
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
    receivedAt: "2026-12-24T11:05:00Z", bankLast4: "7731", lines: [["Deliveries, Dec 21 to 23", 60050], ["Fuel surcharge", 5470]], approvals: [],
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
    id: "p-tidewater", vendorId: "tidewater", billNumber: "TP-20655", billDate: "2026-12-21", dueDate: "2027-01-20", account: "5050",
    summary: "Regular order, above the automatic limit",
    rationale: "Everything matches earlier orders. It only needs you because it is over 1,000.00.",
    receivedAt: "2026-12-22T14:05:00Z", lines: [["Kraft bags, 12 oz", 166000], ["Valve labels", 65250]], approvals: [],
  },
  {
    id: "p-quill", vendorId: "quill", billNumber: "Q-8010", billDate: "2026-12-19", dueDate: "2027-01-18", account: "5050",
    summary: "The lines do not add up to the total",
    rationale: "The bill says 151.40, but its lines add up to 142.40. Two digits may be swapped.",
    receivedAt: "2026-12-22T08:50:00Z", statedTotal: 15140, lines: [["Receipt rolls", 8640], ["Shipping labels", 5600]], approvals: [],
  },
];

function applyAutomatically(books: Books, incoming: Incoming): Books {
  const proposal = proposalFrom(incoming);
  const { books: next, bill } = must(postBill(books, proposal, { actorId: AGENT_ID, now: incoming.receivedAt }));
  const applied: Proposal = { ...proposal, status: "AUTO_APPLIED", decidedAt: incoming.receivedAt, billId: bill.id };
  return { ...next, proposals: [...next.proposals, applied] };
}

export function sampleBooks(): Books {
  const empty: Books = {
    company: "Fernhill Coffee",
    people: PEOPLE,
    vendors: VENDORS,
    periods: OPEN_WHILE_SEEDING,
    policy: { autoLimit: cents(100000), minConfidence: 90, dualApprovalAbove: cents(1000000) },
    journal: [],
    bills: [],
    proposals: [],
  };
  const opening = entryStep("2026-09-25", "OPENING", "opening", "Opening balances", [
    debit("1010", cents(4825000)),
    debit("1040", cents(1260000)),
    debit("1510", cents(3400000)),
    credit("3010", cents(9485000)),
  ]);
  const history = [opening, ...salesSteps(), ...wholesaleSteps(), ...PAST_BILLS.flatMap(billSteps)]
    .filter((step) => step.on <= TODAY)
    .sort((a, b) => a.on.localeCompare(b.on));
  const lived = history.reduce((books, step) => step.run(books), empty);
  const automated = AUTOMATIC.reduce(applyAutomatically, lived);
  return { ...automated, periods: PERIODS, proposals: [...automated.proposals, ...PENDING.map(proposalFrom)] };
}
