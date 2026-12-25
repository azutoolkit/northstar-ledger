import { type FormEvent, useState } from "react";
import { CALLED } from "@/data/connections";
import type { ExportState, Match } from "@/data/exports";
import { useChart } from "@/data/use-ledger";
import { useTotals } from "@/data/use-totals";
import { Trouble } from "@/features/account/parts";
import { useAsking } from "@/features/account/use-asking";
import { longDate, plural } from "@/features/shared/format";
import { Group } from "@/features/shared/group";
import { type AccountCode, accountName } from "@/ledger/accounts";
import { type IsoDate, addDays, monthName } from "@/ledger/calendar";
import { daysBefore, startingBalances } from "@/ledger/export";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { useToasts } from "@/ui/toast";
import type { Exporting } from "./export-screen";
import { type Draft, Matching, chosenFor } from "./matching";

/** Everything somebody decides before the first entry goes. */
export function Setup({ state, exports, changed }: Exporting & { readonly state: ExportState }) {
  const { service, company, months, openingMonth, creates, revision } = state;
  const name = service ? CALLED[service] : "";
  const [month, setMonth] = useState<IsoDate>(months[0] ?? ("" as IsoDate));
  const [draft, setDraft] = useState<Draft>({});
  const [wantsOpening, setWantsOpening] = useState(false);
  const { busy, problem, ask } = useAsking();
  const { show } = useToasts();
  const opening = wantsOpening && month === openingMonth;
  const balances = useBalances(month, opening);

  const matches: readonly Match[] = state.accounts.flatMap((row) => {
    const outsideId = chosenFor(row, draft, state.choices);
    return outsideId ? [{ account: row.account, outsideId }] : [];
  });
  const missing = state.accounts.map(({ account }) => account).filter((account) => !matches.some((match) => match.account === account));

  const save = async (after: (revision: number) => Promise<unknown>) => {
    try {
      await after(matches.length > 0 ? await exports.match(matches, revision) : revision);
    } finally {
      // The first part may have been done, also when the second was not.
      await changed();
    }
  };
  const start = (event: FormEvent) => {
    event.preventDefault();
    void ask(() => save((next) => exports.start(month, opening, next))).then((went) => went && show({ text: `Entries are going to ${name}` }));
  };
  const keep = () => void ask(() => save(() => Promise.resolve())).then((went) => went && show({ text: "Saved. Nothing goes out yet." }));
  const look = () => void ask(async () => { await exports.readAccounts(); await changed(); });
  const create = () => void ask(() => save(() => exports.createAccounts(missing))).then((went) => went && show({ text: `The accounts are in ${name} now` }));

  return (
    <form onSubmit={start} className="space-y-12">
      <p className="max-w-2xl px-3 text-pretty text-muted">
        {name} is connected to {company}. Say from which month on entries go there, and which account belongs to which. Nothing is sent before you press Start.
      </p>
      <Group title="First month">
        <div className="max-w-2xl space-y-4 px-3">
          <Field label="Send entries from">
            {({ className, ...control }) => (
              <select {...control} value={month} onChange={(event) => setMonth(event.target.value as IsoDate)} className={`${className} max-w-60`}>
                {months.map((one) => <option key={one} value={one}>{monthName(one)}</option>)}
              </select>
            )}
          </Field>
          <p className="text-pretty text-muted">You can choose an earlier month later, but not a later one.</p>
          {month === openingMonth && (
            <label className="flex items-start gap-2.5">
              <input type="checkbox" checked={wantsOpening} onChange={(event) => setWantsOpening(event.target.checked)} className="mt-0.5 size-4 accent-accent" />
              <span className="text-pretty">Send the opening balances too <span className="text-muted">Only if {name} does not have them yet.</span></span>
            </label>
          )}
        </div>
      </Group>
      <Group title="Accounts" aside={<Button variant="ghost" disabled={busy} onClick={look}>Look again in {name}</Button>}>
        <p className="mb-5 max-w-2xl px-3 text-pretty text-muted">
          {opening || !month
            ? `Each account in ${name} must be empty when the export begins.`
            : `The amounts are what each account in ${name} must hold at the end of ${longDate(addDays(month, -1))}. If one differs, correct it there first, or both will differ from then on.`}
        </p>
        {!opening && (
          <p className="mb-5 max-w-2xl px-3 text-pretty text-muted">
            This assumes that the year in {name} begins in January. Retained Earnings holds the results of earlier years here. {name} may keep those in an account of its own, so look at both together. If you send several accounts to one, it must hold their sum.
          </p>
        )}
        <Matching state={state} draft={draft} onChoose={(account, id) => setDraft((before) => ({ ...before, [account]: id }))} balances={balances} name={name} />
        {missing.length > 0 && (creates ? <Missing accounts={missing} name={name} busy={busy} onCreate={create} /> : (
          <p className="mt-5 max-w-2xl px-3 text-pretty text-muted">{plural(missing.length, "account has", "accounts have")} no match yet. Make what is missing in {name}, then look again.</p>
        ))}
      </Group>
      <Group title="Before you start">
        <ul className="max-w-2xl list-disc space-y-2 pl-7 text-pretty text-muted">
          <li>If the same bank account, Square or invoices are also entered in {name}, they count twice there. Stop that from {month ? monthName(month) : "then"} on.</li>
          <li>Entries never change in {name}. A correction here goes there as an entry of its own.</li>
          {service === "netsuite" && <li>If NetSuite asks for journals to be approved, they wait there until somebody does.</li>}
        </ul>
        <div className="mt-6 flex flex-wrap items-center justify-end gap-2 px-3">
          <Trouble problem={problem} />
          <Button variant="ghost" disabled={busy || matches.length === 0} onClick={keep}>Save for later</Button>
          <Button type="submit" variant="primary" disabled={busy || missing.length > 0 || !month}>Start export</Button>
        </div>
        {missing.length > 0 && <p className="mt-2 px-3 text-right text-muted">{plural(missing.length, "account still needs", "accounts still need")} a match</p>}
      </Group>
    </form>
  );
}

function useBalances(firstDay: IsoDate, isEmpty: boolean) {
  const days = firstDay ? daysBefore(firstDay) : undefined;
  const accounts = useChart();
  const month = useTotals(days && { kind: "days", ...days.month });
  const year = useTotals(days?.year && { kind: "days", ...days.year });
  if (!month.totals || (days?.year && !year.totals)) return undefined;
  if (isEmpty) return startingBalances(accounts, { ...month.totals, brought: {} });
  return startingBalances(accounts, month.totals, year.totals);
}

interface MissingProps {
  readonly accounts: readonly AccountCode[];
  readonly name: string;
  readonly busy: boolean;
  readonly onCreate: () => void;
}

/** First what would be made, then the button that does it. */
function Missing({ accounts, name, busy, onCreate }: MissingProps) {
  const chart = useChart();
  const [isSure, setIsSure] = useState(false);
  const count = plural(accounts.length, "account", "accounts");
  if (!isSure) {
    return (
      <div className="mt-5 flex flex-wrap items-center justify-between gap-3 px-3">
        <p className="min-w-60 flex-1 text-pretty text-muted">{accounts.length === 1 ? "One account has" : `${accounts.length} accounts have`} no match yet. Choose the right one in the list, or let Northstar make what is missing.</p>
        <Button onClick={() => setIsSure(true)}>Create missing accounts</Button>
      </div>
    );
  }
  return (
    <section aria-label="Accounts to create" className="mx-3 mt-5 rounded-xl border p-4">
      <p className="text-pretty">These are made in {name}, and entries go there:</p>
      <ul className="mt-2 columns-1 gap-6 text-muted sm:columns-2">
        {accounts.map((code) => <li key={code}>{accountName(chart, code)} (Northstar)</li>)}
      </ul>
      <div className="mt-4 flex justify-end gap-2">
        <Button variant="ghost" onClick={() => setIsSure(false)}>Cancel</Button>
        <Button variant="primary" autoFocus disabled={busy} onClick={onCreate}>Create {count} in {name}</Button>
      </div>
    </section>
  );
}
