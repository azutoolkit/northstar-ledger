"use client";

import { type FormEvent, useMemo, useState } from "react";
import { teamOf } from "@/data/accounts";
import { useSession } from "@/data/session";
import { Trouble } from "@/features/account/parts";
import { useAsking } from "@/features/account/use-asking";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { useToasts } from "@/ui/toast";
import { Group } from "@/features/shared/group";

export function Company({ isOwner }: { readonly isOwner: boolean }) {
  const { actor, company, refresh } = useSession();
  const team = useMemo(() => teamOf(actor.id), [actor.id]);
  const { busy, problem, ask } = useAsking();
  const { show } = useToasts();
  const [name, setName] = useState(company);
  const save = async (event: FormEvent) => {
    event.preventDefault();
    if (!(await ask(() => team.renameCompany(name)))) return;
    refresh();
    show({ text: "Company name saved" });
  };
  return (
    <Group title="Company">
      <form onSubmit={save} className="space-y-3 px-3">
        <div className="flex flex-wrap items-end gap-3">
          <div className="max-w-sm min-w-48 flex-1">
            <Field label="Name, also on reminders to customers">
              {({ className, ...control }) => (
                <input {...control} autoComplete="organization" maxLength={80} required disabled={!isOwner} value={name} onChange={(event) => setName(event.target.value)} className={`${className} disabled:text-muted`} />
              )}
            </Field>
          </div>
          {isOwner && name.trim() !== company && <Button type="submit" variant="primary" disabled={busy}>Save name</Button>}
        </div>
        <Trouble problem={problem} />
      </form>
    </Group>
  );
}
