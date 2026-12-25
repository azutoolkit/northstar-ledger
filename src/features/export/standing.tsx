import Link from "next/link";
import { useState } from "react";
import { CALLED } from "@/data/connections";
import type { ExportState, UnsentEntry } from "@/data/exports";
import { useSession } from "@/data/session";
import { Trouble } from "@/features/account/parts";
import { useAsking } from "@/features/account/use-asking";
import { dateTime, mediumDate, plural } from "@/features/shared/format";
import { Group } from "@/features/shared/group";
import { linkStyle } from "@/features/shared/link-style";
import { type IsoDate, monthName } from "@/ledger/calendar";
import { mayApprove } from "@/ledger/books";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { useToasts } from "@/ui/toast";
import type { Exporting } from "./export-screen";
import { useChart } from "@/data/use-ledger";
import { accountName } from "@/ledger/accounts";
import { type Draft, Matching, chosenFor } from "./matching";

/** Does something, and says so when it went well. */
type Does = (what: () => Promise<unknown>, said: string) => Promise<boolean>;

interface StandingProps extends Exporting {
  readonly state: ExportState;
  readonly firstDay: IsoDate;
  readonly isOwner: boolean;
}

/** How far an export that has begun is, and what can still be changed about it. */
export function Standing({ state, firstDay, isOwner, exports, changed }: StandingProps) {
  const { service, company, live, trouble, counts, startedAt, startedBy, unsent, opening } = state;
  const chart = useChart();
  const { actor } = useSession();
  const { busy, problem, ask } = useAsking();
  const { show } = useToasts();
  const name = service ? CALLED[service] : "";
  const does: Does = async (what, said) => {
    const went = await ask(async () => {
      await what();
      await changed();
    });
    if (went) show({ text: said });
    return went;
  };
  const { all = 0, sent = 0, refused = 0, held = 0, early = 0, lastSentAt } = counts ?? {};
  const waiting = all - sent - refused - held;
  const unmatched = state.accounts.filter(({ outsideId }) => !outsideId);

  return (
    <div className="space-y-14">
      <section className="px-3">
        <h2 className="sr-only">Where the export is</h2>
        <p className="text-base font-medium">
          {howFar(sent, refused + held, waiting, name)}
        </p>
        <p className="mt-0.5 text-pretty text-muted">
          {[`${company}, from ${monthName(firstDay)} on`, lastSentAt && `last sent ${dateTime(lastSentAt)}`, startedBy && startedAt && `started by ${startedBy} on ${mediumDate(startedAt)}`].filter(Boolean).join(", ")}
        </p>
        {!live && (
          <p className="mt-3 max-w-2xl text-pretty text-stop">
            {trouble ?? `No company in ${name} is chosen.`} Nothing goes out until then. <Link href="/settings/connections#accounting" className={`text-ink ${linkStyle}`}>Go to settings</Link>
          </p>
        )}
        {unmatched.length > 0 && (
          <p className="mt-3 max-w-2xl text-pretty text-stop">
            {unmatched.map(({ account }) => accountName(chart, account)).join(", ")} {unmatched.length === 1 ? "has" : "have"} no account in {name} yet. Entries that need one wait. Choose it below, under Change accounts.
          </p>
        )}
        {live && waiting > 0 && unmatched.length === 0 && <p className="mt-3 text-muted">The rest follows by itself. You can leave this page.</p>}
        {early > 0 && (
          <p className="mt-3 max-w-2xl text-pretty text-muted">
            {plural(early, "entry", "entries")} posted since the export began {early === 1 ? "is" : "are"} not sent, because of a date before {monthName(firstDay)}{opening ? "" : ", or because opening balances stay out"}. Enter {early === 1 ? "it" : "them"} in {name} by hand.
          </p>
        )}
        <Trouble problem={problem} />
      </section>
      {unsent.length > 0 && (
        <Unsent entries={unsent} total={refused} name={name} mayChange={mayApprove(actor)} busy={busy} onTryAgain={(id) => void does(() => exports.tryAgain(id), id ? "It is sent again" : "They are sent again")} />
      )}
      {isOwner && live && (
        <>
          <Accounts state={state} name={name} busy={busy} does={does} exports={exports} />
          <Earlier key={firstDay} state={state} firstDay={firstDay} busy={busy} onBegin={(month, opening) => void does(() => exports.start(month, opening, state.revision), `Entries from ${monthName(month)} on are going to ${name}`)} />
        </>
      )}
    </div>
  );
}

function howFar(sent: number, stuck: number, waiting: number, name: string): string {
  const all = sent + stuck + waiting;
  if (all === 0) return `No entries to send to ${name} yet`;
  if (waiting > 0) return `${sent} of ${plural(all, "entry is", "entries are")} in ${name}`;
  if (stuck > 0) return `${plural(sent, "entry is", "entries are")} in ${name}, ${stuck} not`;
  return all === 1 ? `The one entry is in ${name}` : `All ${all} entries are in ${name}`;
}

interface UnsentProps {
  readonly entries: readonly UnsentEntry[];
  readonly total: number;
  readonly name: string;
  readonly mayChange: boolean;
  readonly busy: boolean;
  readonly onTryAgain: (id?: string) => void;
}

function Unsent({ entries, total, name, mayChange, busy, onTryAgain }: UnsentProps) {
  const shown = entries.filter(({ refused }) => refused).length;
  return (
    <Group title="Not sent" aside={mayChange && total > 1 && <Button disabled={busy} onClick={() => onTryAgain()}>Try all again</Button>}>
      <ul className="divide-y border-y">
        {entries.map(({ id, number, postingDate, description, reason, refused, takenBack, takenBackOn }) => (
          <li key={id} className="flex flex-wrap items-start justify-between gap-x-4 gap-y-2 px-3 py-3">
            <div className="min-w-56 flex-1">
              <p><Link href={`/ledger?entry=${id}`} className="hover:underline">{description}</Link></p>
              <p className="figures text-muted">Entry {number}, {mediumDate(postingDate)}</p>
              <p className={`mt-1 max-w-xl text-pretty ${refused && !takenBack ? "text-stop" : "text-muted"}`}>
                {refused ? reason : `${reason} ${name} is asked again by itself.`}
                {takenBack && " It was reversed here in the same month, so nothing is missing there."}
                {takenBackOn && !takenBack && ` It was reversed here on ${mediumDate(takenBackOn)}, and that waits for it.`}
              </p>
            </div>
            {mayChange && refused && <Button disabled={busy} aria-label={`Try again with entry ${number}`} onClick={() => onTryAgain(id)}>Try again</Button>}
          </li>
        ))}
      </ul>
      {total > shown && <p className="mt-3 px-3 text-muted">These are the first {shown} of {total}.</p>}
    </Group>
  );
}

interface AccountsProps extends Pick<Exporting, "exports"> {
  readonly state: ExportState;
  readonly name: string;
  readonly busy: boolean;
  readonly does: Does;
}

function Accounts({ state, name, busy, does, exports }: AccountsProps) {
  const [isOpen, setIsOpen] = useState(false);
  const [draft, setDraft] = useState<Draft>({});
  const close = () => {
    setDraft({});
    setIsOpen(false);
  };
  const matches = state.accounts.flatMap((row) => {
    const outsideId = chosenFor(row, draft, state.choices);
    return outsideId && outsideId !== row.outsideId ? [{ account: row.account, outsideId }] : [];
  });
  if (!isOpen) {
    return (
      <Group title="Accounts" aside={<Button onClick={() => setIsOpen(true)}>Change accounts</Button>}>
        <p className="max-w-2xl px-3 text-pretty text-muted">{state.accounts.every(({ outsideId }) => outsideId) && `Every account here has one in ${name}. `}A change counts for entries that go from then on.</p>
      </Group>
    );
  }
  return (
    <Group title="Accounts" aside={<Button variant="ghost" disabled={busy} onClick={() => void does(exports.readAccounts, `These are the accounts in ${name} now`)}>Look again in {name}</Button>}>
      <Matching state={state} draft={draft} onChoose={(account, id) => setDraft((before) => ({ ...before, [account]: id }))} name={name} />
      <div className="mt-5 flex justify-end gap-2 px-3">
        <Button variant="ghost" onClick={close}>Cancel</Button>
        <Button variant="primary" disabled={busy || matches.length === 0} onClick={() => void does(() => exports.match(matches, state.revision), "Entries go to these accounts from now on").then((went) => went && close())}>Save accounts</Button>
      </div>
    </Group>
  );
}

interface EarlierProps {
  readonly state: ExportState;
  readonly firstDay: IsoDate;
  readonly busy: boolean;
  readonly onBegin: (month: IsoDate, opening: boolean) => void;
}

/** The first month can still become an earlier one. */
function Earlier({ state: { months, opening }, firstDay, busy, onBegin }: EarlierProps) {
  const earlier = months.filter((month) => month < firstDay);
  const [month, setMonth] = useState<IsoDate | "">("");
  if (earlier.length === 0) return null;
  return (
    <Group title="Earlier months">
      <div className="flex flex-wrap items-end gap-3 px-3">
        <Field label="Send entries from">
          {({ className, ...control }) => (
            <select {...control} value={month} onChange={(event) => setMonth(event.target.value as IsoDate)} className={`${className} min-w-52`}>
              <option value="" disabled>Choose a month</option>
              {earlier.map((one) => <option key={one} value={one}>{monthName(one)}</option>)}
            </select>
          )}
        </Field>
        <Button disabled={busy || !month} onClick={() => month && onBegin(month, opening)}>Send earlier entries too</Button>
      </div>
      <p className="mt-3 max-w-2xl px-3 text-pretty text-muted">The balances there must then not hold what happened in these months already, or it counts twice.</p>
    </Group>
  );
}
