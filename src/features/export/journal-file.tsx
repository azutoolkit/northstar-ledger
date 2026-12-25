import { type FormEvent, useState } from "react";
import { today } from "@/data/clock";
import { useSession } from "@/data/session";
import { Group } from "@/features/shared/group";
import { type IsoDate, addDays, isIsoDate, monthStart } from "@/ledger/calendar";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { saveFile } from "@/ui/save-file";

/** One file holds a year at most. */
const MOST_DAYS = 365;

/** Every line of the journal, for software that cannot be connected. */
export function JournalFile({ firstDay }: { readonly firstDay: IsoDate | undefined }) {
  const { client, actor } = useSession();
  const [from, setFrom] = useState<string>(monthStart(today()));
  const [to, setTo] = useState<string>(today());
  const [state, setState] = useState<"ready" | "busy" | "failed">("ready");
  const wrong = !isIsoDate(from) || !isIsoDate(to) ? undefined : from > to ? "This is before the first day." : to > addDays(from, MOST_DAYS) ? "Choose a year at most." : undefined;

  const submit = async (event: FormEvent) => {
    event.preventDefault();
    if (wrong || !isIsoDate(from) || !isIsoDate(to)) return;
    setState("busy");
    try {
      const text = await client.journalFile(actor.id, from, to);
      // The mark at the start tells Excel that this is UTF-8.
      saveFile(new Blob(["\uFEFF", text], { type: "text/csv;charset=utf-8" }), `journal-${from}_${to}.csv`);
      setState("ready");
    } catch {
      setState("failed");
    }
  };
  return (
    <Group title="Download as a file">
      <form onSubmit={(event) => void submit(event)} className="px-3">
        <p className="mb-5 max-w-2xl text-pretty text-muted">Every line of the journal as CSV, for your accountant or for software that is not listed here.</p>
        <div className="flex flex-wrap items-start gap-3">
          <Field label="From">{({ className, ...control }) => <input {...control} type="date" required min={firstDay} value={from} onChange={(event) => setFrom(event.target.value)} className={`${className} max-w-40`} />}</Field>
          <Field label="To" error={wrong}>{({ className, ...control }) => <input {...control} type="date" required min={firstDay} value={to} onChange={(event) => setTo(event.target.value)} className={`${className} max-w-40`} />}</Field>
          <Button type="submit" className="mt-6.5" disabled={state === "busy" || Boolean(wrong)}>Download CSV</Button>
        </div>
        {state === "failed" && <p role="alert" className="mt-3 text-stop">The file could not be made. Check your connection, then try again.</p>}
      </form>
    </Group>
  );
}
