import type { Service } from "@/ledger/payouts";
import { type Method, ask } from "./server";

export interface Place {
  readonly id: string;
  readonly name: string;
}

/** A company's account at a payment service, as people may see it. Its keys stay on the server. */
export interface Connection {
  readonly service: Service;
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
  readonly revision: number;
}

/** What may be done with connections, as somebody who is signed in. Only an owner may change them. */
export const connectionsOf = (personId: string) => {
  const answer = async <T>(method: Method, path: string, body?: object): Promise<T> =>
    (await (await ask(method, `/v1/connections${path}`, body, { "X-Northstar-Person": personId })).json()) as T;
  return {
    list: () => answer<readonly Connection[]>("GET", ""),
    /** The address where somebody allows access. */
    begin: async (service: Service) => (await answer<{ readonly address: string }>("POST", `/${service}/begin`, {})).address,
    finish: (state: string, code: string) => answer<Connection>("POST", "/finish", { state, code }),
    connectPayPal: (clientId: string, secret: string) => answer<Connection>("POST", "/paypal", { clientId, secret }),
    choosePlace: ({ service, revision }: Connection, placeId: string) => answer<Connection>("POST", `/${service}/place`, { placeId, revision }),
    disconnect: (service: Service) => answer<{ readonly connection: Connection; readonly revoked: boolean; readonly shared: boolean; readonly unfinished: number }>("DELETE", `/${service}`),
  };
};
