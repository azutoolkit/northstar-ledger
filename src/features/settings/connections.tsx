"use client";

import { type FormEvent, useCallback, useState } from "react";
import type { Connection } from "@/data/connections";
import { useConnections } from "@/data/use-connections";
import { Trouble } from "@/features/account/parts";
import { useAsking } from "@/features/account/use-asking";
import { dateTime, mediumDate } from "@/features/shared/format";
import { Group } from "@/features/shared/group";
import { linkStyle } from "@/features/shared/link-style";
import { SERVICE_NAMES, type Service } from "@/ledger/payouts";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { SkeletonRows } from "@/ui/states";
import { useToasts } from "@/ui/toast";

const ABOUT: Readonly<Record<Service, string>> = {
  square: "Customers pay by card on Square's page. Payments, fees and payouts come into the books by themselves.",
  paypal: "Customers pay with PayPal. Payments, fees and withdrawals come into the books by themselves.",
};

export function Connections({ isOwner }: { readonly isOwner: boolean }) {
  const { list, unreachable, reload, ...rest } = useConnections();
  // Whoever comes back from a service lands here, and the page above loads in its own time.
  const arrive = useCallback((element: HTMLElement | null) => {
    if (element && location.hash === "#connections") element.scrollIntoView({ block: "center" });
  }, []);
  return (
    <Group title="Connections">
      {list ? (
        <ul ref={arrive} id="connections">
          {list.map((connection) => (
            <Card key={connection.service} connection={connection} isOwner={isOwner} {...rest} />
          ))}
        </ul>
      ) : unreachable ? (
        <div className="flex items-center justify-between gap-4 px-3">
          <p className="text-muted">The connections could not be loaded.</p>
          <Button onClick={() => void reload()}>Try again</Button>
        </div>
      ) : (
        <SkeletonRows label="Loading connections" />
      )}
    </Group>
  );
}

interface CardProps extends Pick<ReturnType<typeof useConnections>, "connections" | "put"> {
  readonly connection: Connection;
  readonly isOwner: boolean;
}

function Card({ connection, isOwner, connections, put }: CardProps) {
  const { service, status, offered, sandbox, problem: wrong } = connection;
  const { busy, problem, ask } = useAsking();
  const { show } = useToasts();
  const [open, setOpen] = useState<"keys" | "leaving" | null>(null);
  const name = SERVICE_NAMES[service];
  const isOff = status === "DISCONNECTED";

  const begin = () => (service === "square" ? void ask(async () => location.assign(await connections.begin(service))) : setOpen("keys"));
  const change = async (doing: () => Promise<Connection>, said: string) => {
    const went = await ask(async () => void put(await doing()));
    if (!went) return;
    setOpen(null);
    show({ text: said });
  };
  const disconnect = async () => {
    const went = await ask(async () => {
      const { connection: left, ...end } = await connections.disconnect(service);
      put(left);
      show({ text: afterLeaving(name, end) });
    });
    if (went) setOpen(null);
  };

  return (
    <li className="border-b px-3 py-4 last:border-b-0">
      <div className="flex flex-wrap items-start gap-x-4 gap-y-3">
        <div className="min-w-56 flex-1">
          <h3 className="font-medium">
            {name}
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
            {!isOff && <Button variant="ghost" disabled={busy || open === "leaving"} onClick={() => setOpen("leaving")} aria-label={`Disconnect ${name}`}>Disconnect</Button>}
          </div>
        )}
      </div>
      {wrong && <p className="mt-2 max-w-xl text-pretty text-stop">{wrong}</p>}
      {status === "CHOOSING" && isOwner && (
        <Places connection={connection} busy={busy} onChoose={(id) => void change(() => connections.choosePlace(connection, id), `${name} is connected`)} />
      )}
      {open === "keys" && (
        <PayPalKeys busy={busy} sandbox={sandbox} onCancel={() => setOpen(null)} onSend={(id, secret) => void change(() => connections.connectPayPal(id, secret), `${name} is connected`)} />
      )}
      {open === "leaving" && (
        <div className="mt-3 flex flex-wrap items-center justify-between gap-3">
          <p className="min-w-56 flex-1 text-pretty text-muted">
            Customers can no longer pay with {name}, and nothing more comes in from there. What is in the books stays. Do it after the last payout has arrived.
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

function Standing({ connection: { service, status, offered, account, place, by, connectedAt, workedAt } }: { readonly connection: Connection }) {
  if (status === "DISCONNECTED") {
    return <p className="mt-0.5 max-w-xl text-pretty text-muted">{offered ? ABOUT[service] : `${SERVICE_NAMES[service]} is not set up here yet. Whoever runs Northstar for you can do that.`}</p>;
  }
  return (
    <>
      <p className="mt-0.5">{[account, place].filter(Boolean).join(", ")}</p>
      <p className="text-muted">
        {[by && connectedAt && `Connected by ${by} on ${mediumDate(connectedAt)}`, workedAt && `last heard from ${dateTime(workedAt)}`].filter(Boolean).join(", ")}
      </p>
    </>
  );
}

interface PlacesProps {
  readonly connection: Connection;
  readonly busy: boolean;
  readonly onChoose: (id: string) => void;
}

function Places({ connection: { places = [] }, busy, onChoose }: PlacesProps) {
  const [chosen, setChosen] = useState("");
  const submit = (event: FormEvent) => {
    event.preventDefault();
    onChoose(chosen);
  };
  return (
    <form onSubmit={submit} className="mt-4 flex max-w-md flex-wrap items-end gap-3">
      <div className="min-w-48 flex-1">
        <Field label="Which location are these books for?">
          {(control) => (
            <select {...control} required value={chosen} onChange={(event) => setChosen(event.target.value)}>
              <option value="" disabled>Choose a location</option>
              {places.map(({ id, name }) => <option key={id} value={id}>{name}</option>)}
            </select>
          )}
        </Field>
      </div>
      <Button type="submit" variant="primary" disabled={busy || !chosen}>Use this location</Button>
    </form>
  );
}

interface KeysProps {
  readonly busy: boolean;
  readonly sandbox: boolean;
  readonly onCancel: () => void;
  readonly onSend: (clientId: string, secret: string) => void;
}

/** PayPal lets a company in only through an app of its own. */
function PayPalKeys({ busy, sandbox, onCancel, onSend }: KeysProps) {
  const submit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const form = new FormData(event.currentTarget);
    onSend(String(form.get("clientId") ?? ""), String(form.get("secret") ?? ""));
  };
  return (
    <form onSubmit={submit} className="mt-4 rounded-xl border p-4">
      <ol className="mb-5 list-decimal space-y-1.5 pl-5 text-pretty marker:text-muted">
        <li>
          Open <a href="https://developer.paypal.com/dashboard/applications/" target="_blank" rel="noreferrer" className={linkStyle}>your apps at PayPal</a> and sign in with your business account.
        </li>
        <li>Choose {sandbox ? "Sandbox" : "Live"} at the top, then create an app. Call it Northstar.</li>
        <li>Under Features, keep “Accept payments” and tick “Transaction search”. Save. PayPal can take some hours until this counts.</li>
        <li>Copy the client ID and the secret to here.</li>
      </ol>
      <div className="grid gap-x-3 gap-y-4 sm:grid-cols-2">
        <Field label="Client ID">{(control) => <input {...control} name="clientId" autoComplete="off" spellCheck={false} maxLength={200} required autoFocus />}</Field>
        <Field label="Secret">{(control) => <input {...control} name="secret" type="password" autoComplete="off" maxLength={200} required />}</Field>
      </div>
      <p className="mt-3 text-pretty text-muted">The secret is stored encrypted and never shown again.</p>
      <div className="mt-4 flex justify-end gap-2">
        <Button variant="ghost" onClick={onCancel}>Cancel</Button>
        <Button type="submit" variant="primary" disabled={busy}>Connect PayPal</Button>
      </div>
    </form>
  );
}

/** What is left to do at the service itself. */
function afterLeaving(name: string, { revoked, shared, unfinished }: { readonly revoked: boolean; readonly shared: boolean; readonly unfinished: number }): string {
  if (unfinished > 0) return `${name} is disconnected, but ${unfinished === 1 ? "a customer" : `${unfinished} customers`} may still pay on a page that is open. Look for payments at ${name} in the next days.`;
  if (revoked) return `${name} is disconnected`;
  if (shared) return `${name} is disconnected here. Another company still uses the same account.`;
  return `${name} is disconnected here. Also remove Northstar in your ${name} account.`;
}
