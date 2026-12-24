"use client";

import { useQueryClient } from "@tanstack/react-query";
import { useCallback, useState } from "react";
import { CALLED, type Connectable, type Connection, isBank } from "@/data/connections";
import { useConnections } from "@/data/use-connections";
import { BOOKS_KEY } from "@/data/use-ledger";
import { Trouble } from "@/features/account/parts";
import { useAsking } from "@/features/account/use-asking";
import { dateTime, mediumDate } from "@/features/shared/format";
import { Group } from "@/features/shared/group";
import { Button } from "@/ui/button";
import { SkeletonRows } from "@/ui/states";
import { useToasts } from "@/ui/toast";
import { MercuryToken, PayPalKeys, Places } from "./connection-forms";

const ABOUT: Readonly<Record<Connectable, string>> = {
  square: "Customers pay by card on Square's page. Payments, fees and payouts come into the books by themselves.",
  paypal: "Customers pay with PayPal. Payments, fees and withdrawals come into the books by themselves.",
  plaid: "Sign in at your bank once, and its transactions come into the books by themselves. This works with most banks in the United States. Northstar never sees your password.",
  mercury: "Transactions come into the books by themselves, read with a token that cannot move money.",
};

const TITLES: Readonly<Record<Connectable, string>> = { square: "Square", paypal: "PayPal", plaid: "Bank account", mercury: "Mercury" };

const capital = (text: string): string => text.charAt(0).toUpperCase() + text.slice(1);

/** One bank at a time, so the others are not offered beside it. */
function banksIn(list: readonly Connection[]): readonly Connection[] {
  const banks = list.filter(({ service }) => isBank(service));
  const connected = banks.filter(({ status }) => status !== "DISCONNECTED");
  return connected.length > 0 ? connected : banks;
}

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
          cards("connections", list.filter(({ service }) => !isBank(service)))
        ) : unreachable ? (
          <div className="flex items-center justify-between gap-4 px-3">
            <p className="text-muted">The connections could not be loaded.</p>
            <Button onClick={() => void reload()}>Try again</Button>
          </div>
        ) : (
          <SkeletonRows label="Loading connections" />
        )}
      </Group>
      {list && <Group title="Bank">{cards("bank", banksIn(list))}</Group>}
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

  // Square and the banks have a page to go to. The others take keys here.
  const begin = () => (service === "square" || service === "plaid" ? void ask(async () => location.assign(await connections.begin(service))) : setOpen("keys"));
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
      {open === "leaving" && (
        <div className="mt-3 flex flex-wrap items-center justify-between gap-3">
          <p className="min-w-56 flex-1 text-pretty text-muted">
            {isBank(service)
              ? "Nothing more comes in from the bank. What is in the books stays, and you can import statements again."
              : `Customers can no longer pay with ${name}, and nothing more comes in from there. What is in the books stays. Do it after the last payout has arrived.`}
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

/** What is left to do at the service itself. */
function afterLeaving(service: Connectable, { revoked, shared, unfinished }: { readonly revoked: boolean; readonly shared: boolean; readonly unfinished: number }): string {
  const name = CALLED[service];
  if (unfinished > 0) return `${name} is disconnected, but ${unfinished === 1 ? "a customer" : `${unfinished} customers`} may still pay on a page that is open. Look for payments at ${name} in the next days.`;
  if (revoked) return `${capital(name)} is disconnected`;
  if (service === "plaid") return "Your bank is disconnected here. Northstar keeps asking Plaid to end the access too.";
  if (service === "mercury") return "Mercury is disconnected here. Also delete the token in your Mercury account.";
  if (shared) return `${name} is disconnected here. Another company still uses the same account.`;
  return `${name} is disconnected here. Also remove Northstar in your ${name} account.`;
}
