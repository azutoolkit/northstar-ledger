import { type FormEvent, useState } from "react";
import { today } from "@/data/clock";
import { type Connection, isBank } from "@/data/connections";
import { mediumDate } from "@/features/shared/format";
import { linkStyle } from "@/features/shared/link-style";
import { type IsoDate, addDays } from "@/ledger/calendar";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";

/** What a bank can still tell. */
const MOST_DAYS = 730;

interface PlacesProps {
  readonly connection: Connection;
  readonly busy: boolean;
  readonly onChoose: (id: string, from?: IsoDate) => void;
}

/** Which location of a seller, or which account at a bank. For a bank it says from which day its lines come in. */
export function Places({ connection: { service, places = [], from }, busy, onChoose }: PlacesProps) {
  const [chosen, setChosen] = useState(places.length === 1 ? (places[0]?.id ?? "") : "");
  const [day, setDay] = useState("");
  const thing = isBank(service) ? "account" : service === "xero" ? "company" : service === "netsuite" ? "subsidiary" : "location";
  const asksDay = isBank(service) && !from;
  const submit = (event: FormEvent) => {
    event.preventDefault();
    onChoose(chosen, asksDay ? (day as IsoDate) : undefined);
  };
  return (
    <form onSubmit={submit} className="mt-4 max-w-2xl">
      <div className="flex flex-wrap items-end gap-3">
        <div className="min-w-64 flex-1">
          <Field label={`Which ${thing} are these books for?`}>
            {(control) => (
              <select {...control} required value={chosen} onChange={(event) => setChosen(event.target.value)}>
                <option value="" disabled>Choose {thing === "account" ? "an" : "a"} {thing}</option>
                {places.map(({ id, name }) => <option key={id} value={id}>{name}</option>)}
              </select>
            )}
          </Field>
        </div>
        {asksDay && (
          <Field label="Read lines from">
            {(control) => <input {...control} type="date" required min={addDays(today(), -MOST_DAYS)} max={today()} value={day} onChange={(event) => setDay(event.target.value)} />}
          </Field>
        )}
        <Button type="submit" variant="primary" disabled={busy || !chosen || (asksDay && !day)}>Use this {thing}</Button>
      </div>
      {isBank(service) && (
        <p className="mt-3 text-pretty text-muted">
          {from
            ? `Lines from ${mediumDate(from)} on come in. The ones that are in the books already are recognized, and not added again.`
            : "The books have nothing from the bank yet. What moved before this day does not come in, and belongs in the opening balances."}
        </p>
      )}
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
export function PayPalKeys({ busy, sandbox, onCancel, onSend }: KeysProps) {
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

interface TokenProps {
  readonly busy: boolean;
  readonly sandbox: boolean;
  readonly onCancel: () => void;
  readonly onSend: (token: string) => void;
}

/** Mercury lets a company in with a token that somebody there makes. */
export function MercuryToken({ busy, sandbox, onCancel, onSend }: TokenProps) {
  const submit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    onSend(String(new FormData(event.currentTarget).get("token") ?? "").trim());
  };
  return (
    <form onSubmit={submit} className="mt-4 rounded-xl border p-4">
      <ol className="mb-5 list-decimal space-y-1.5 pl-5 text-pretty marker:text-muted">
        <li>
          Open <a href={sandbox ? "https://sandbox.mercury.com/settings/tokens" : "https://app.mercury.com/settings/tokens"} target="_blank" rel="noreferrer" className={linkStyle}>your API tokens at Mercury</a> and sign in.
        </li>
        <li>Add a token. Call it Northstar, and choose “Read Only”. Then it can never move money.</li>
        <li>Copy the whole token to here, with “secret-token:” at its beginning.</li>
      </ol>
      <Field label="Token">{(control) => <input {...control} name="token" type="password" autoComplete="off" maxLength={500} required autoFocus />}</Field>
      <p className="mt-3 text-pretty text-muted">The token is stored encrypted and never shown again.</p>
      <div className="mt-4 flex justify-end gap-2">
        <Button variant="ghost" onClick={onCancel}>Cancel</Button>
        <Button type="submit" variant="primary" disabled={busy}>Connect Mercury</Button>
      </div>
    </form>
  );
}
