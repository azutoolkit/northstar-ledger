"use client";

import { type FormEvent, useState } from "react";
import { useSession } from "@/data/session";
import { useFullFile } from "@/data/use-vendor-totals";
import { Trouble } from "@/features/account/parts";
import { useAsking } from "@/features/account/use-asking";
import { CodeField } from "@/features/shared/code-field";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { saveFile } from "@/ui/save-file";
import { useToasts } from "@/ui/toast";

/** Asks for the password again: whoever finds this screen open must not get anybody's tax number. */
export function FullFile({ year, onDone }: { readonly year: number; readonly onDone: () => void }) {
  const { twoStep } = useSession();
  const take = useFullFile();
  const { show } = useToasts();
  const asking = useAsking();
  const [password, setPassword] = useState("");
  const [code, setCode] = useState("");
  const submit = async (event: FormEvent) => {
    event.preventDefault();
    const went = await asking.ask(async () => {
      const file = await take(year, password, code.trim());
      saveFile(new Blob(["\uFEFF", file], { type: "text/csv;charset=utf-8" }), `1099-${year}-full.csv`);
    });
    if (!went) return;
    show({ text: "The file is in your downloads. Delete it once it is used." });
    onDone();
  };
  return (
    <form onSubmit={(event) => void submit(event)} className="space-y-4 px-5 pt-3 pb-5">
      <p className="text-pretty text-muted">It holds the tax numbers of every vendor who reached the limit. Every owner sees below the report that you took it out, and when.</p>
      <Field label="Your password">
        {(control) => <input {...control} type="password" autoFocus autoComplete="current-password" required value={password} onChange={(event) => setPassword(event.target.value)} />}
      </Field>
      {twoStep && <CodeField value={code} onChange={setCode} />}
      <Trouble problem={asking.problem} />
      <div className="flex justify-end gap-2">
        <Button variant="ghost" onClick={onDone}>Cancel</Button>
        <Button type="submit" variant="primary" disabled={asking.busy || !password || (twoStep && !code.trim())}>Download</Button>
      </div>
    </form>
  );
}
