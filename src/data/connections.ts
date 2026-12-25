import type { IsoDate } from "@/ledger/calendar";
import type { Cents } from "@/ledger/money";
import { SERVICE_NAMES, type Service } from "@/ledger/payouts";
import { type Method, ask } from "./server";

/** Where a bank's lines come from. */
export type BankService = "plaid" | "mercury";
/** Where entries go. */
export type AccountingService = "quickbooks" | "xero" | "netsuite";
export type Connectable = Service | BankService | AccountingService;

/** As in the middle of a sentence. */
export const CALLED: Readonly<Record<Connectable, string>> = { ...SERVICE_NAMES, plaid: "your bank", mercury: "Mercury", quickbooks: "QuickBooks", xero: "Xero", netsuite: "NetSuite" };

export const isBank = (service: Connectable): service is BankService => service === "plaid" || service === "mercury";
export const isAccounting = (service: Connectable): service is AccountingService => service === "quickbooks" || service === "xero" || service === "netsuite";

export interface Place {
  readonly id: string;
  readonly name: string;
}

/** A company's account at a payment service or a bank, as people may see it. Its keys stay on the server. */
export interface Connection {
  readonly service: Connectable;
  /** False when whoever runs Northstar has not set the service up. */
  readonly offered: boolean;
  /** Play money, for trying things out. */
  readonly sandbox: boolean;
  readonly status: "CHOOSING" | "CONNECTED" | "BROKEN" | "DISCONNECTED";
  readonly account?: string;
  readonly place?: string;
  /** To choose from. */
  readonly places?: readonly Place[];
  readonly problem?: string;
  readonly by?: string;
  readonly connectedAt?: string;
  readonly workedAt?: string;
  /** The day from which a bank's lines come in. Missing while choosing, when the books cannot tell. */
  readonly from?: IsoDate;
  /** What the bank said it holds. */
  readonly balance?: Cents;
  readonly revision: number;
}

/** What may be done with connections, as somebody who is signed in. Only an owner may change them. */
export const connectionsOf = (personId: string) => {
  const answer = async <T>(method: Method, path: string, body?: object): Promise<T> =>
    (await (await ask(method, `/v1/connections${path}`, body, { "X-Northstar-Person": personId })).json()) as T;
  return {
    list: () => answer<readonly Connection[]>("GET", ""),
    /** The address where somebody allows access. */
    begin: async (service: Connectable) => (await answer<{ readonly address: string }>("POST", `/${service}/begin`, {})).address,
    /** Nobody brings a code back from a bank. The server asks what came of it. */
    /** `realmId` is the company, which only Intuit names. */
    finish: (state: string, code?: string, realmId?: string) => answer<Connection>("POST", "/finish", { state, code, realmId }),
    connectPayPal: (clientId: string, secret: string) => answer<Connection>("POST", "/paypal", { clientId, secret }),
    connectMercury: (token: string) => answer<Connection>("POST", "/mercury", { token }),
    /** What somebody uploads in NetSuite. The key that belongs to it stays on the server. */
    netSuiteCertificate: () => answer<{ readonly certificate: string; readonly endsOn: IsoDate }>("POST", "/netsuite/certificate", {}),
    connectNetSuite: (keys: { readonly address: string; readonly clientId: string; readonly certificateId: string }) => answer<Connection>("POST", "/netsuite", keys),
    choosePlace: ({ service, revision }: Connection, placeId: string, from?: IsoDate) => answer<Connection>("POST", `/${service}/place`, { placeId, revision, from }),
    refresh: (service: Connectable) => answer<Connection>("POST", `/${service}/refresh`, {}),
    disconnect: (service: Connectable) =>
      answer<{ readonly connection: Connection; readonly revoked: boolean; readonly shared: boolean; readonly unfinished: number }>("DELETE", `/${service}`),
  };
};
