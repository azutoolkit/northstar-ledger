import type { AccountCode, AccountCategory } from "@/ledger/accounts";
import type { IsoDate } from "@/ledger/calendar";
import type { AccountingService } from "./connections";
import { type Method, ask } from "./server";

/** An account in the other software. */
export interface OutsideAccount {
  readonly id: string;
  readonly name: string;
  readonly code?: string;
  readonly category: AccountCategory;
  /** Why entries cannot go there. */
  readonly barred?: string;
}

/** One of our accounts, and where it goes there. */
export interface AccountRow {
  readonly account: AccountCode;
  readonly outsideId?: string;
  /** The one there that seems to be the same, while none is chosen. */
  readonly suggestedId?: string;
}

/** An entry that did not arrive. */
export interface UnsentEntry {
  readonly id: string;
  readonly number: number;
  readonly postingDate: IsoDate;
  readonly description: string;
  readonly reason: string;
  /** Nothing more happens to it until somebody tries again. */
  readonly refused: boolean;
  /** It was taken back here within its month, so it is missing in no month. */
  readonly takenBack: boolean;
  readonly takenBackOn?: IsoDate;
}

/** How far entries are at the accounting software. Without one, there are only the months. */
export interface ExportState {
  /** An export may begin with one of these, the newest first. */
  readonly months: readonly IsoDate[];
  /** The only one of them opening balances can go along with. */
  readonly openingMonth?: IsoDate;
  readonly service?: AccountingService;
  /** What the company is called there. */
  readonly company?: string;
  readonly live: boolean;
  /** What keeps all entries here. */
  readonly trouble?: string;
  /** Whether Northstar can make accounts there. */
  readonly creates: boolean;
  /** When the accounts there were read. */
  readonly readAt?: string;
  readonly choices: readonly OutsideAccount[];
  readonly accounts: readonly AccountRow[];
  /** Set once it has begun. */
  readonly firstDay?: IsoDate;
  readonly opening: boolean;
  readonly startedAt?: string;
  readonly startedBy?: string;
  readonly counts?: {
    readonly all: number;
    readonly sent: number;
    readonly refused: number;
    /** These take back a refused one, and wait for it. */
    readonly held: number;
    /** Posted since it began, for a day before its first or about opening balances that stay out. */
    readonly early: number;
    readonly lastSentAt?: string;
  };
  readonly unsent: readonly UnsentEntry[];
  readonly revision: number;
}

export interface Match {
  readonly account: AccountCode;
  readonly outsideId: string | null;
}

/** What may be done with the export, as somebody who is signed in. */
export const exportsOf = (personId: string) => {
  const answer = async <T>(method: Method, path: string, body?: object, key?: string): Promise<T> =>
    (await (await ask(method, `/v1/export${path}`, body, { "X-Northstar-Person": personId, ...(key ? { "Idempotency-Key": key } : {}) })).json()) as T;
  const command = async (path: string, body: object): Promise<number> => (await answer<{ readonly revision: number }>("POST", path, body, crypto.randomUUID())).revision;
  return {
    state: () => answer<ExportState>("GET", ""),
    /** Looks which accounts there are. */
    readAccounts: () => answer<ExportState>("POST", "/accounts/refresh", {}),
    createAccounts: (accounts: readonly AccountCode[]) => answer<ExportState>("POST", "/accounts/create", { accounts }),
    /** These answer with the next revision. */
    match: (matches: readonly Match[], revision: number) => command("/accounts", { matches, revision }),
    start: (from: IsoDate, opening: boolean, revision: number) => command("/start", { from, opening, revision }),
    /** One entry that was refused, or all of them. */
    tryAgain: (entryId?: string) => command("/retry", entryId ? { entryId } : {}),
  };
};
