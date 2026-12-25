import { type FormEvent, useEffect, useRef, useState } from "react";
import type { connectionsOf } from "@/data/connections";
import { Trouble } from "@/features/account/parts";
import { useAsking } from "@/features/account/use-asking";
import { longDate } from "@/features/shared/format";
import type { IsoDate } from "@/ledger/calendar";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { saveFile } from "@/ui/save-file";

type Connections = ReturnType<typeof connectionsOf>;

interface StepsProps {
  readonly busy: boolean;
  readonly connections: Connections;
  readonly onCancel: () => void;
  readonly onSend: (keys: Parameters<Connections["connectNetSuite"]>[0]) => void;
}

/** What the role needs, by the tab NetSuite lists it under. */
const PERMISSIONS = [
  ["Transactions", "Make Journal Entry (Full)"],
  ["Reports", "SuiteAnalytics Workbook (Edit)"],
  ["Lists", "Accounts, Currency and Subsidiaries (View)"],
  ["Setup", "REST Web Services and Log in using OAuth 2.0 Access Tokens (Full)"],
] as const;

const Menu = ({ path }: { readonly path: readonly string[] }) => <strong className="font-medium">{path.join(" > ")}</strong>;

/** NetSuite lets others in with a certificate that somebody there takes. Northstar keeps the key that belongs to it. */
export function NetSuiteSteps({ busy, connections, onCancel, onSend }: StepsProps) {
  const [made, setMade] = useState<{ readonly certificate: string; readonly endsOn: IsoDate } | null>(null);
  const { problem, ask } = useAsking();
  const hasAsked = useRef(false);
  useEffect(() => {
    if (hasAsked.current) return;
    hasAsked.current = true;
    void ask(async () => setMade(await connections.netSuiteCertificate()));
  }, [ask, connections]);

  const submit = (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const form = new FormData(event.currentTarget);
    const typed = (name: string) => String(form.get(name) ?? "").trim();
    onSend({ address: typed("address"), clientId: typed("clientId"), certificateId: typed("certificateId") });
  };
  return (
    <form onSubmit={submit} className="mt-4 rounded-xl border p-4">
      <ol className="mb-5 list-decimal space-y-3 pl-5 text-pretty marker:text-muted">
        <li>
          <Menu path={["Setup", "Company", "Enable Features"]} />: under SuiteCloud, turn on Client SuiteScript, Server SuiteScript, REST Web Services and OAuth 2.0. Under Analytics, turn on SuiteAnalytics Workbook.
        </li>
        <li>
          <Menu path={["Setup", "Users/Roles", "Manage Roles", "New"]} />: make a role called Northstar with these permissions, and no others. Give it to the user Northstar should act as.
          <ul className="mt-1.5 space-y-0.5 text-muted">
            {PERMISSIONS.map(([tab, names]) => <li key={tab}>{tab}: {names}</li>)}
          </ul>
        </li>
        <li>
          <Menu path={["Setup", "Integration", "Manage Integrations", "New"]} />: call it Northstar. Tick Client Credentials (Machine to Machine) Grant and REST Web Services, and nothing else. Save, and copy the client ID. NetSuite shows it only once.
        </li>
        <li>
          <Menu path={["Setup", "Integration", "Manage Authentication", "OAuth 2.0 Client Credentials (M2M) Setup", "Create New"]} />: choose the user, the role and the integration, and upload this certificate. Copy the certificate ID.
          <div className="mt-2">
            <Button disabled={!made} onClick={() => made && saveFile(new Blob([made.certificate], { type: "application/x-pem-file" }), "northstar-certificate.pem")}>Download certificate</Button>
            {made && <p className="mt-1.5 text-muted">It works until {longDate(made.endsOn)}. Northstar writes to the owners a month before.</p>}
            <Trouble problem={problem} />
          </div>
        </li>
        <li>
          <Menu path={["Setup", "Company", "Company Information", "Company URLs"]} />: copy the address next to SuiteTalk.
        </li>
      </ol>
      <div className="grid gap-x-3 gap-y-4 sm:grid-cols-2">
        <Field label="Client ID">{(control) => <input {...control} name="clientId" autoComplete="off" spellCheck={false} maxLength={200} required autoFocus />}</Field>
        <Field label="Certificate ID">{(control) => <input {...control} name="certificateId" autoComplete="off" spellCheck={false} maxLength={200} required />}</Field>
        <div className="sm:col-span-2">
          <Field label="SuiteTalk address">
            {(control) => <input {...control} name="address" type="url" placeholder="https://1234567.suitetalk.api.netsuite.com" autoComplete="off" spellCheck={false} maxLength={200} required />}
          </Field>
        </div>
      </div>
      <div className="mt-4 flex justify-end gap-2">
        <Button variant="ghost" onClick={onCancel}>Cancel</Button>
        <Button type="submit" variant="primary" disabled={busy || !made}>Connect NetSuite</Button>
      </div>
    </form>
  );
}
