export type AccountCategory = "Asset" | "Liability" | "Equity" | "Revenue" | "Expense";

/** What the cash flow statement has to know: something kept for years, or money that was borrowed. */
export type AccountPurpose = "LASTING" | "LOAN";

interface SystemAccount {
  readonly name: string;
  readonly purpose?: AccountPurpose;
  /** Counts against its category, so its normal side is the opposite one. */
  readonly contra?: true;
  /** The rules post to it by themselves, so a company cannot do without it. */
  readonly needed?: true;
}

/** What every company starts with. The rules name these by their numbers. */
const SYSTEM = {
  "1010": { name: "Cash", needed: true },
  "1015": { name: "Money at Plaid", needed: true },
  "1020": { name: "Accounts Receivable", needed: true },
  "1025": { name: "Allowance for Bad Debt", contra: true, needed: true },
  "1030": { name: "AR Clearing", needed: true },
  "1040": { name: "Inventory" },
  "1050": { name: "Prepaid Expenses" },
  "1510": { name: "Equipment", purpose: "LASTING" },
  "1520": { name: "Accumulated Depreciation", contra: true },
  "2010": { name: "Accounts Payable", needed: true },
  "2020": { name: "AP Clearing", needed: true },
  "2030": { name: "Credit Cards" },
  "2100": { name: "Sales Tax Payable", needed: true },
  "2200": { name: "Payroll Liabilities" },
  "2300": { name: "Customer Deposits", needed: true },
  "2500": { name: "Loans", purpose: "LOAN" },
  "3010": { name: "Owner's Equity" },
  "3020": { name: "Retained Earnings" },
  "4010": { name: "Sales Revenue", needed: true },
  "4020": { name: "Sales Returns", contra: true, needed: true },
  "5010": { name: "Software" },
  "5020": { name: "Rent" },
  "5030": { name: "Merchant Fees", needed: true },
  "5040": { name: "Professional Services" },
  "5050": { name: "Office & Packaging", needed: true },
  "5060": { name: "Utilities" },
  "5070": { name: "Marketing" },
  "5080": { name: "Repairs & Maintenance" },
  "5090": { name: "Freight" },
  "5100": { name: "Bank Fees" },
} as const satisfies Record<string, SystemAccount>;

export type SystemCode = keyof typeof SYSTEM;
declare const own: unique symbol;
/** The number of an account: one that every company has, or one it added. */
export type AccountCode = SystemCode | (string & { readonly [own]: true });

export interface Account {
  readonly code: AccountCode;
  readonly name: string;
  readonly purpose?: AccountPurpose;
  /** It can no longer be chosen. What was booked to it stays. */
  readonly retired?: true;
}

/** The accounts of one company, by number. */
export type Chart = readonly Account[];

const isSystemCode = (code: string): code is SystemCode => Object.hasOwn(SYSTEM, code);
const detailsOf = (code: AccountCode): SystemAccount | undefined => (isSystemCode(code) ? SYSTEM[code] : undefined);

const systemAccount = (code: SystemCode): Account => {
  const { name, purpose }: SystemAccount = SYSTEM[code];
  return { code, name, ...(purpose ? { purpose } : {}) };
};

export const SYSTEM_CHART: Chart = Object.keys(SYSTEM).filter(isSystemCode).sort().map(systemAccount);

/** Whether a number has the shape of an account's. Only a chart knows whether there is one. */
export const isAccountCode = (text: string): text is AccountCode => /^[1-9][0-9]{3,5}$/.test(text);

/** The number says what an account is, so no statement of the past can change when a chart does. */
const CATEGORIES: Readonly<Record<string, AccountCategory>> = { "1": "Asset", "2": "Liability", "3": "Equity", "4": "Revenue" };
export const categoryOf = (code: AccountCode): AccountCategory => CATEGORIES[code.charAt(0)] ?? "Expense";

/** Accounts a year's result is made of. The others stand in the balance sheet. */
export const isResult = (code: AccountCode): boolean => ["Revenue", "Expense"].includes(categoryOf(code));

export const isDebitNormal = (code: AccountCode): boolean => ["Asset", "Expense"].includes(categoryOf(code)) !== Boolean(detailsOf(code)?.contra);

export const isOwnAccount = (code: AccountCode): boolean => !isSystemCode(code);

export const isNeeded = (code: AccountCode): boolean => Boolean(detailsOf(code)?.needed);

/** What only its documents may move. */
export const isControl = (code: AccountCode): boolean => ["1010", "1015", "1020", "1030", "2010", "2020", "2300"].includes(code);

const isBillable = (code: AccountCode): boolean => categoryOf(code) === "Expense" || code === "1040" || code === "1510" || (isOwnAccount(code) && categoryOf(code) === "Asset");

const isDirect = (code: AccountCode): boolean =>
  categoryOf(code) === "Expense" || ["4010", "3010", "2030", "2100", "2200", "2500"].includes(code) || (isOwnAccount(code) && categoryOf(code) !== "Asset");

export const findAccount = (accounts: Chart, code: string): Account | undefined => accounts.find((account) => account.code === code);

/** One that was removed since is called by its number. */
export const accountName = (accounts: Chart, code: AccountCode): string => findAccount(accounts, code)?.name ?? code;

const inUse = (accounts: Chart): Chart => accounts.filter(({ retired }) => !retired);

/** Accounts a vendor bill may be charged to. Control accounts are left out: only the ledger posts to those. */
export const billableAccounts = (accounts: Chart): Chart => inUse(accounts).filter(({ code }) => isBillable(code));

/**
 * Where money without a document may go: what is owed besides bills is paid straight from the bank. Control accounts are left
 * out, because they must agree with their documents.
 */
export const directAccounts = (accounts: Chart): Chart => inUse(accounts).filter(({ code }) => isDirect(code));

/** What an invoice may be for. Returns have an account of their own. */
export const revenueAccounts = (accounts: Chart): Chart => inUse(accounts).filter(({ code }) => categoryOf(code) === "Revenue" && code !== "4020");

/** What opening balances may name, besides what comes from the bank and the open documents. */
export const typedAccounts = (accounts: Chart): Chart => inUse(accounts).filter(({ code }) => !isControl(code));

/** Why this account cannot be chosen here. */
export function whyNot(accounts: Chart, code: AccountCode, otherwise: (name: string) => string): string {
  const account = findAccount(accounts, code);
  if (!account) return `There is no account ${code}.`;
  return account.retired ? `${account.name} is retired. Choose another account.` : otherwise(account.name);
}
