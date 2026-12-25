"use client";

import { type FormEvent, useState } from "react";
import type { Access, Team, TeamMember } from "@/data/accounts";
import { useSession } from "@/data/session";
import { useTeam } from "@/data/use-team";
import { Trouble } from "@/features/account/parts";
import { useAsking } from "@/features/account/use-asking";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { SkeletonRows } from "@/ui/states";
import { useToasts } from "@/ui/toast";
import { CodeField } from "@/features/shared/code-field";
import { Group } from "@/features/shared/group";

const ROLES: readonly { readonly value: Access; readonly label: string; readonly can: string }[] = [
  { value: "OWNER", label: "Owner", can: "do everything, including people, limits and closing months" },
  { value: "BOOKKEEPER", label: "Bookkeeper", can: "do all daily work" },
  { value: "VIEWER", label: "Viewer", can: "look, and change nothing" },
];
const isAccess = (value: string): value is Access => ROLES.some((role) => role.value === value);
const accessIn = (value: string): Access => (isAccess(value) ? value : "VIEWER");

const options = ROLES.map(({ value, label }) => (
  <option key={value} value={value}>{label}</option>
));

export function People({ isOwner }: { readonly isOwner: boolean }) {
  const { team, members, unreachable, reload } = useTeam();
  const [isInviting, setIsInviting] = useState(false);
  return (
    <Group title="People" aside={isOwner && !isInviting && <Button onClick={() => setIsInviting(true)}>Invite somebody</Button>}>
      {isInviting && <Invite team={team} reload={reload} onDone={() => setIsInviting(false)} />}
      {members ? (
        <ul>
          {members.map((member) => (
            <Member key={member.person.id} team={team} member={member} isOwner={isOwner} reload={reload} />
          ))}
        </ul>
      ) : unreachable ? (
        <div className="flex items-center justify-between gap-4 px-3">
          <p className="text-muted">The list could not be loaded.</p>
          <Button onClick={() => void reload()}>Try again</Button>
        </div>
      ) : (
        <SkeletonRows label="Loading people" />
      )}
    </Group>
  );
}

interface InviteProps {
  readonly team: Team;
  readonly reload: () => Promise<void>;
  readonly onDone: () => void;
}

function Invite({ team, reload, onDone }: InviteProps) {
  const { busy, problem, ask } = useAsking();
  const { show } = useToasts();
  const { twoStep } = useSession();
  const [access, setAccess] = useState<Access>("BOOKKEEPER");
  const [code, setCode] = useState("");
  const submit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const form = new FormData(event.currentTarget);
    const email = String(form.get("email") ?? "");
    const went = await ask(async () => {
      await team.invite(String(form.get("name") ?? ""), email, access, code.trim());
      await reload();
    });
    if (!went) return;
    show({ text: `An invitation is on its way to ${email}` });
    onDone();
  };
  return (
    <form onSubmit={submit} className="mx-3 mb-6 rounded-xl border p-4">
      <div className="grid gap-x-3 gap-y-4 sm:grid-cols-2">
        <Field label="Name">{(control) => <input {...control} name="name" autoComplete="off" maxLength={80} required autoFocus />}</Field>
        <Field label="Email">{(control) => <input {...control} name="email" type="email" autoComplete="off" maxLength={254} required />}</Field>
        <Field label="Role">
          {(control) => (
            <select {...control} value={access} onChange={(event) => setAccess(accessIn(event.target.value))}>
              {options}
            </select>
          )}
        </Field>
        <p className="self-end pb-2 text-pretty text-muted">They can {ROLES.find(({ value }) => value === access)?.can}.</p>
        {twoStep && <CodeField value={code} onChange={setCode} />}
      </div>
      <Trouble problem={problem} />
      <div className="mt-4 flex justify-end gap-2">
        <Button variant="ghost" onClick={onDone}>Cancel</Button>
        <Button type="submit" variant="primary" disabled={busy || (twoStep && code.trim() === "")}>Send invitation</Button>
      </div>
    </form>
  );
}

interface MemberProps {
  readonly team: Team;
  readonly member: TeamMember;
  readonly isOwner: boolean;
  readonly reload: () => Promise<void>;
}

function Member({ team, member: { person, joined }, isOwner, reload }: MemberProps) {
  const { actor, twoStep, refresh } = useSession();
  const { busy, problem, ask } = useAsking();
  const { show } = useToasts();
  const [isLeaving, setIsLeaving] = useState(false);
  /** The role that waits for a code. */
  const [next, setNext] = useState<Access | null>(null);
  const isMe = person.id === actor.id;
  const role = ROLES.find(({ value }) => value === person.access)?.label;

  const give = (access: Access, code = "") =>
    void change(async () => {
      await team.change(person, access, code);
      setNext(null);
    }, `${person.name} is ${access === "OWNER" ? "an owner" : `a ${access.toLowerCase()}`} now`);

  const change = async (doing: () => Promise<void>, said: string) => {
    const went = await ask(async () => {
      await doing();
      // Whoever changed themselves may not be allowed to ask for more.
      if (isMe) refresh();
      await reload();
    });
    if (went) show({ text: said });
  };

  return (
    <li className="border-b px-3 py-3 last:border-b-0">
      <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
        <div className="min-w-48 flex-1">
          <p className="truncate font-medium">
            {person.name}
            {isMe && <span className="font-normal text-muted"> (you)</span>}
          </p>
          <p className="truncate text-muted">{joined ? person.email : `${person.email ?? ""}, has not joined yet`}</p>
        </div>
        {isOwner ? (
          <div className="flex flex-wrap items-center gap-2">
            {!joined && (
              <Button variant="ghost" disabled={busy} onClick={() => change(() => team.inviteAgain(person), `A new invitation is on its way to ${person.name}`)}>
                Send again
              </Button>
            )}
            <select
              aria-label={`Role of ${person.name}`}
              className="h-9 rounded-lg border border-line-strong bg-canvas px-3 transition hover:border-muted disabled:opacity-45"
              value={next ?? person.access}
              disabled={busy}
              onChange={(event) => {
                const access = accessIn(event.target.value);
                if (twoStep) setNext(access === person.access ? null : access);
                else give(access);
              }}
            >
              {options}
            </select>
            <Button variant="danger" aria-label={`Remove ${person.name}`} disabled={busy || isLeaving} onClick={() => setIsLeaving(true)}>Remove</Button>
          </div>
        ) : (
          <p className="text-muted">{role}</p>
        )}
      </div>
      {next && <RoleCode busy={busy} label={`Make ${next === "OWNER" ? "an owner" : `a ${next.toLowerCase()}`}`} onCancel={() => setNext(null)} onSend={(code) => give(next, code)} />}
      {isLeaving && (
        <div className="mt-3 flex flex-wrap items-center justify-between gap-3">
          <p className="min-w-48 flex-1 text-pretty text-muted">{isMe ? "You are" : `${person.name} is`} signed out at once and cannot come back in. The name stays on past decisions.</p>
          <div className="flex gap-2">
            <Button variant="ghost" onClick={() => setIsLeaving(false)}>Keep</Button>
            <Button variant="danger" autoFocus disabled={busy} onClick={() => change(() => team.remove(person), `${person.name} was removed`)}>
              Remove from company
            </Button>
          </div>
        </div>
      )}
      <Trouble problem={problem} />
    </li>
  );
}

interface RoleCodeProps {
  readonly busy: boolean;
  readonly label: string;
  readonly onCancel: () => void;
  readonly onSend: (code: string) => void;
}

function RoleCode({ busy, label, onCancel, onSend }: RoleCodeProps) {
  const [code, setCode] = useState("");
  const submit = (event: FormEvent) => {
    event.preventDefault();
    onSend(code.trim());
  };
  return (
    <form noValidate onSubmit={submit} className="mt-3 flex flex-wrap items-end justify-between gap-3">
      <CodeField value={code} onChange={setCode} autoFocus />
      <div className="flex gap-2">
        <Button variant="ghost" onClick={onCancel}>Cancel</Button>
        <Button type="submit" variant="primary" disabled={busy || code.trim() === ""}>{label}</Button>
      </div>
    </form>
  );
}
