"use client";

import { useQueryClient } from "@tanstack/react-query";
import { useCallback, useState } from "react";
import Link from "next/link";
import { CALLED, type Connectable, type Connection, isAccounting, isBank } from "@/data/connections";
import { useConnections } from "@/data/use-connections";
import { BOOKS_KEY } from "@/data/use-ledger";
import { Trouble } from "@/features/account/parts";
import { useAsking } from "@/features/account/use-asking";
import { dateTime, mediumDate } from "@/features/shared/format";
import { linkStyle } from "@/features/shared/link-style";
import { Group } from "@/features/shared/group";
import { Button } from "@/ui/button";
import { SkeletonRows } from "@/ui/states";
import { useToasts } from "@/ui/toast";
import { NetSuiteSteps } from "./netsuite-steps";
import { MercuryToken, PayPalKeys, Places } from "./connection-forms";

const ABOUT: Readonly<Record<Connectable, string>> = {
  square: "Customers pay by card on Square's page. Payments, fees and payouts come into the books by themselves.",
  paypal: "Customers pay with PayPal. Payments, fees and withdrawals come into the books by themselves.",
  plaid: "Sign in at your bank once, and its transactions come into the books by themselves. This works with most banks in the United States. Northstar never sees your password.",
  mercury: "Transactions come into the books by themselves, read with a token that cannot move money.",
  quickbooks: "Sign in at Intuit, and every entry goes to QuickBooks Online within minutes.",
  xero: "Sign in at Xero, and every entry goes there within minutes, as a manual journal.",
  netsuite: "Every entry goes to NetSuite within minutes. Somebody who manages NetSuite has to prepare it once, which takes about 15 minutes.",
};

const TITLES: Readonly<Record<Connectable, string>> = { square: "Square", paypal: "PayPal", plaid: "Bank account", mercury: "Mercury", quickbooks: "QuickBooks", xero: "Xero", netsuite: "NetSuite" };

const capital = (text: string): string => text.charAt(0).toUpperCase() + text.slice(1);

/** Of these there is one at a time, so the others are not offered beside it. */
function oneOf(list: readonly Connection[], isOne: (service: Connectable) => boolean): readonly Connection[] {
  const all = list.filter(({ service }) => isOne(service));
  const connected = all.filter(({ status }) => status !== "DISCONNECTED");
  return connected.length > 0 ? connected : all;
}

/** These have a page to go to. The others take keys here. */
const SIGNED_IN: readonly Connectable[] = ["square", "plaid", "quickbooks", "xero"];

export function Connections({ isOwner }: { readonly isOwner: boolean }) {
  const { list, unreachable, reload, ...rest } = useConnections();
  // Whoever comes back from a service lands here, and the page above loads in its own time.
  const arrive = useCallback((element: HTMLElement | null) => {
    if (element && location.hash === `#${element.id}`) element.scrollIntoView({ block: "center" });
  }, []);
  const cards = (id: string, shown: readonly Connection[]) => (
    <ul ref={arrive} id={id}>
      {shown.map((connection) => (
        <Card key={connection.service} connection={connection} isOwner={isOwner} {...rest} />
      ))}
    </ul>
  );
  return (
    <>
      <Group title="Connections">
        {list ? (
          cards("connections", list.filter(({ service }) => !isBank(service) && !isAccounting(service)))
        ) : unreachable ? (
          <div className="flex items-center justify-between gap-4 px-3">
            <p className="text-muted">The connections could not be loaded.</p>
            <Button onClick={() => void reload()}>Try again</Button>
          </div>
        ) : (
          <SkeletonRows label="Loading connections" />
        )}
      </Group>
      {list && <Group title="Bank">{cards("bank", oneOf(list, isBank))}</Group>}
      {list && <Group title="Accounting">{cards("accounting", oneOf(list, isAccounting))}</Group>}
    </>
  );
}

interface CardProps extends Pick<ReturnType<typeof useConnections>, "connections" | "put"> {
  readonly connection: Connection;
  readonly isOwner: boolean;
}

function Card({ connection, isOwner, connections, put }: CardProps) {
  const { service, status, offered, sandbox, problem: wrong } = connection;
  const queries = useQueryClient();
  const { busy, problem, ask } = useAsking();
  const { show } = useToasts();
  const [open, setOpen] = useState<"keys" | "leaving" | null>(null);
  const name = CALLED[service];
  const isOff = status === "DISCONNECTED";

  const begin = () => (SIGNED_IN.includes(service) ? void ask(async () => location.assign(await connections.begin(service))) : setOpen("keys"));
  const change = async (doing: () => Promise<Connection>, said: (after: Connection) => string) => {
    let after = connection;
    const went = await ask(async () => {
      after = await doing();
      put(after);
    });
    if (!went) return;
    setOpen(null);
    // What is wrong is on the card.
    if (after.status !== "BROKEN") show({ text: said(after) });
  };
  const connected = ({ status: now }: Connection) => (now === "CHOOSING" ? `One more choice for ${name}` : `${capital(name)} is connected`);
  const refresh = () =>
    change(async () => {
      const after = await connections.refresh(service);
      await queries.invalidateQueries({ queryKey: BOOKS_KEY });
      return after;
    }, () => (service === "plaid" ? "Up to date. A payment can take some hours until your bank tells of it." : "Up to date"));
  const disconnect = async () => {
    const went = await ask(async () => {
      const { connection: left, ...end } = await connections.disconnect(service);
      put(left);
      show({ text: afterLeaving(service, end) });
    });
    if (went) setOpen(null);
  };
  const form = { busy, sandbox, onCancel: () => setOpen(null) };

  return (
    <li className="border-b px-3 py-4 last:border-b-0">
      <div className="flex flex-wrap items-start gap-x-4 gap-y-3">
        <div className="min-w-56 flex-1">
          <h3 className="font-medium">
            {TITLES[service]}
            {sandbox && <span className="font-normal text-muted"> (sandbox, play money)</span>}
          </h3>
          <Standing connection={connection} />
        </div>
        {isOwner && open !== "keys" && (
          <div className="flex flex-wrap gap-2">
            {(isOff || status === "BROKEN") && offered && (
              <Button variant={isOff ? "secondary" : "primary"} disabled={busy} onClick={begin} aria-label={`${isOff ? "Connect" : "Reconnect"} ${name}`}>
                {isOff ? "Connect" : "Reconnect"}
              </Button>
            )}
            {service === "netsuite" && status === "CONNECTED" && <Button disabled={busy} onClick={() => setOpen("keys")}>New certificate</Button>}
            {isBank(service) && status === "CONNECTED" && <Button disabled={busy} onClick={() => void refresh()}>Update now</Button>}
            {!isOff && <Button variant="ghost" disabled={busy || open === "leaving"} onClick={() => setOpen("leaving")} aria-label={`Disconnect ${name}`}>Disconnect</Button>}
          </div>
        )}
      </div>
      {wrong && <p className="mt-2 max-w-xl text-pretty text-stop">{wrong}</p>}
      {status === "CHOOSING" && isOwner && (
        <Places key={connection.revision} connection={connection} busy={busy} onChoose={(id, from) => void change(() => connections.choosePlace(connection, id, from), connected)} />
      )}
      {open === "keys" && service === "paypal" && <PayPalKeys {...form} onSend={(id, secret) => void change(() => connections.connectPayPal(id, secret), connected)} />}
      {open === "keys" && service === "mercury" && <MercuryToken {...form} onSend={(token) => void change(() => connections.connectMercury(token), connected)} />}
      {open === "keys" && service === "netsuite" && (
        <NetSuiteSteps busy={busy} connections={connections} onCancel={form.onCancel} onSend={(keys) => void change(() => connections.connectNetSuite(keys), connected)} />
      )}
      {isAccounting(service) && status === "CONNECTED" && open === null && (
        <p className="mt-2"><Link href="/export" className={linkStyle}>See the accounting export</Link></p>
      )}
      {open === "leaving" && (
        <div className="mt-3 flex flex-wrap items-center justify-between gap-3">
          <p className="min-w-56 flex-1 text-pretty text-muted">
            {whenLeaving(service)}
          </p>
          <div className="flex gap-2">
            <Button variant="ghost" onClick={() => setOpen(null)}>Keep</Button>
            <Button variant="danger" autoFocus disabled={busy} onClick={() => void disconnect()}>Disconnect {name}</Button>
          </div>
        </div>
      )}
      <Trouble problem={problem} />
    </li>
  );
}

function Standing({ connection: { service, status, offered, account, place, by, connectedAt, workedAt, from } }: { readonly connection: Connection }) {
  if (status === "DISCONNECTED") {
    return <p className="mt-0.5 max-w-xl text-pretty text-muted">{offered ? ABOUT[service] : `${isBank(service) ? "Signing in at a bank" : CALLED[service]} is not set up here yet. Whoever runs Northstar for you can do that.`}</p>;
  }
  const isReading = isBank(service) && status !== "CHOOSING" && from;
  return (
    <>
      <p className="mt-0.5">{[account, place].filter(Boolean).join(", ")}</p>
      <p className="text-muted">
        {[by && connectedAt && `Connected by ${by} on ${mediumDate(connectedAt)}`, isReading && `reads from ${mediumDate(from)} on`, workedAt && `last heard from ${dateTime(workedAt)}`].filter(Boolean).join(", ")}
      </p>
    </>
  );
}

function whenLeaving(service: Connectable): string {
  const name = CALLED[service];
  if (isBank(service)) return "Nothing more comes in from the bank. What is in the books stays, and you can import statements again.";
  if (isAccounting(service)) return `No more entries go to ${name}. What was sent stays there. When you connect the same company again, the export goes on where it stopped.`;
  return `Customers can no longer pay with ${name}, and nothing more comes in from there. What is in the books stays. Do it after the last payout has arrived.`;
}

/** What is left to do at the service itself. */
function afterLeaving(service: Connectable, { revoked, shared, unfinished }: { readonly revoked: boolean; readonly shared: boolean; readonly unfinished: number }): string {
  const name = CALLED[service];
  if (unfinished > 0) return `${name} is disconnected, but ${unfinished === 1 ? "a customer" : `${unfinished} customers`} may still pay on a page that is open. Look for payments at ${name} in the next days.`;
  if (revoked) return `${capital(name)} is disconnected`;
  if (service === "plaid") return "Your bank is disconnected here. Northstar keeps asking Plaid to end the access too.";
  if (service === "mercury") return "Mercury is disconnected here. Also delete the token in your Mercury account.";
  if (service === "netsuite") return "NetSuite is disconnected here. Also revoke the certificate there.";
  if (shared) return `${name} is disconnected here. Another company still uses the same account.`;
  return `${name} is disconnected here. Also remove Northstar in your ${name} account.`;
}
