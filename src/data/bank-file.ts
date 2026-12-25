import type { BankAccount, BankFileSettings } from "@/ledger/bank-file";
import { ask } from "./server";

/** What an owner sees of the settings: only the end of the company's own account. */
export interface BankFileShown extends Omit<BankFileSettings, "balancedBy"> {
  readonly balancedLast4?: string;
  readonly savedBy: string;
  readonly savedAt: string;
}

export interface BankFileDetails extends Omit<BankFileSettings, "balancedBy"> {
  readonly balancedBy?: BankAccount;
}

interface Answer {
  readonly settings?: BankFileShown;
}

/** What is written into a company's bank files. Only an owner may see or change it. */
export const bankFileOf = (personId: string) => {
  const by = { "X-Northstar-Person": personId };
  return {
    read: async (): Promise<BankFileShown | null> => ((await (await ask("GET", "/v1/bank-file", undefined, by)).json()) as Answer).settings ?? null,
    save: async (details: BankFileDetails): Promise<BankFileShown | null> => ((await (await ask("PUT", "/v1/bank-file", details, by)).json()) as Answer).settings ?? null,
  };
};
