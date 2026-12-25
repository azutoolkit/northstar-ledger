export type AccountCategory = "Asset" | "Liability" | "Equity" | "Revenue" | "Expense";

interface AccountDetails {
  readonly name: string;
  readonly category: AccountCategory;
  /** Counts against its category, so its normal side is the opposite one. */
  readonly contra?: true;
}

const CHART = {
  "1010": { name: "Cash", category: "Asset" },
  "1015": { name: "Money at Plaid", category: "Asset" },
  "1020": { name: "Accounts Receivable", category: "Asset" },
  "1025": { name: "Allowance for Bad Debt", category: "Asset", contra: true },
  "1030": { name: "AR Clearing", category: "Asset" },
  "1040": { name: "Inventory", category: "Asset" },
  "1050": { name: "Prepaid Expenses", category: "Asset" },
  "1510": { name: "Equipment", category: "Asset" },
  "1520": { name: "Accumulated Depreciation", category: "Asset", contra: true },
  "2010": { name: "Accounts Payable", category: "Liability" },
  "2020": { name: "AP Clearing", category: "Liability" },
  "2030": { name: "Credit Cards", category: "Liability" },
  "2100": { name: "Sales Tax Payable", category: "Liability" },
  "2200": { name: "Payroll Liabilities", category: "Liability" },
  "2500": { name: "Loans", category: "Liability" },
  "3010": { name: "Owner's Equity", category: "Equity" },
  "3020": { name: "Retained Earnings", category: "Equity" },
  "4010": { name: "Sales Revenue", category: "Revenue" },
  "4020": { name: "Sales Returns", category: "Revenue", contra: true },
  "5010": { name: "Software", category: "Expense" },
  "5020": { name: "Rent", category: "Expense" },
  "5030": { name: "Merchant Fees", category: "Expense" },
  "5040": { name: "Professional Services", category: "Expense" },
  "5050": { name: "Office & Packaging", category: "Expense" },
  "5060": { name: "Utilities", category: "Expense" },
  "5070": { name: "Marketing", category: "Expense" },
  "5080": { name: "Repairs & Maintenance", category: "Expense" },
  "5090": { name: "Freight", category: "Expense" },
  "5100": { name: "Bank Fees", category: "Expense" },
} as const satisfies Record<string, AccountDetails>;

export type AccountCode = keyof typeof CHART;

export interface Account {
  readonly code: AccountCode;
  readonly name: string;
  readonly category: AccountCategory;
}

export const isAccountCode = (code: string): code is AccountCode => Object.hasOwn(CHART, code);

export const accountOf = (code: AccountCode): Account => ({ code, name: CHART[code].name, category: CHART[code].category });

export const ACCOUNTS: readonly Account[] = Object.keys(CHART).filter(isAccountCode).sort().map(accountOf);

/** Accounts a vendor bill may be charged to. Control accounts are left out: only the ledger posts to those. */
export const isBillable = (code: AccountCode): boolean => CHART[code].category === "Expense" || code === "1040" || code === "1510";
export const BILLABLE_ACCOUNTS: readonly Account[] = ACCOUNTS.filter(({ code }) => isBillable(code));

/** What only its documents may move. */
export const isControl = (code: AccountCode): boolean => ["1010", "1015", "1020", "1030", "2010", "2020"].includes(code);

export const isDebitNormal = (code: AccountCode): boolean => {
  const { category, contra }: AccountDetails = CHART[code];
  return (category === "Asset" || category === "Expense") !== Boolean(contra);
};
