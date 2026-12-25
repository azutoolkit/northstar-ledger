"use client";

import { type FormEvent, type ReactNode, useMemo, useState } from "react";
import { encode } from "uqr";
import { renameSelf, securityOf } from "@/data/accounts";
import { useTeam } from "@/data/use-team";
import { useSession } from "@/data/session";
import { SHORTEST_PASSWORD, Trouble } from "@/features/account/parts";
import { useAsking } from "@/features/account/use-asking";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { useToasts } from "@/ui/toast";
import { Group } from "@/features/shared/group";

export function Account() {
  return (
    <Group title="Your account">
      <ul>
        <Name />
        <Password />
        <TwoStep />
      </ul>
    </Group>
  );
}

function Row({ title, detail, button, children }: { readonly title: string; readonly detail: string; readonly button: ReactNode; readonly children?: ReactNode }) {
  return (
    <li className="border-b px-3 py-3.5 last:border-b-0">
      <div className="flex flex-wrap items-center justify-between gap-x-6 gap-y-2">
        <div className="min-w-48 flex-1">
          <h3 className="font-medium">{title}</h3>
          <p className="text-pretty text-muted">{detail}</p>
        </div>
        {button}
      </div>
      {children && <div className="mt-4 max-w-sm">{children}</div>}
    </li>
  );
}

const textIn = (event: FormEvent<HTMLFormElement>, name: string): string => String(new FormData(event.currentTarget).get(name) ?? "");

/** What protects the account asks for the password again: somebody may have walked up to an open screen. */
function CurrentPassword() {
  return (
    <Field label="Your password now">
      {(control) => <input {...control} name="password" type="password" autoComplete="current-password" required />}
    </Field>
  );
}

interface AskPasswordProps {
  readonly label: string;
  readonly onSubmit: (event: FormEvent<HTMLFormElement>) => Promise<boolean>;
  readonly onCancel: () => void;
  readonly asking: ReturnType<typeof useAsking>;
  readonly children: ReactNode;
}

function Asking({ label, onSubmit, onCancel, asking, children }: AskPasswordProps) {
  return (
    <form
      onSubmit={(event) => {
        event.preventDefault();
        void onSubmit(event);
      }}
      className="space-y-4"
    >
      {children}
      <Trouble problem={asking.problem} />
      <div className="flex gap-2">
        <Button type="submit" variant="primary" disabled={asking.busy}>{label}</Button>
        <Button variant="ghost" onClick={onCancel}>Cancel</Button>
      </div>
    </form>
  );
}

function Name() {
  const { actor, refresh } = useSession();
  const { reload } = useTeam();
  const { show } = useToasts();
  const asking = useAsking();
  const [isOpen, setIsOpen] = useState(false);
  const submit = async (event: FormEvent<HTMLFormElement>) => {
    const name = textIn(event, "name");
    const went = await asking.ask(() => renameSelf(actor.id, name));
    if (went) {
      setIsOpen(false);
      refresh();
      void reload();
      show({ text: "Your name is changed" });
    }
    return went;
  };
  return (
    <Row title={actor.name} detail="How others see you, also on what you approved before." button={!isOpen && <Button onClick={() => setIsOpen(true)}>Change name</Button>}>
      {isOpen && (
        <Asking label="Save name" onSubmit={submit} onCancel={() => setIsOpen(false)} asking={asking}>
          <Field label="Your name">{(control) => <input {...control} name="name" autoComplete="name" maxLength={80} defaultValue={actor.name} required autoFocus />}</Field>
        </Asking>
      )}
    </Row>
  );
}

function Password() {
  const { actor } = useSession();
  const security = securityOf(actor.id);
  const { show } = useToasts();
  const asking = useAsking();
  const [isOpen, setIsOpen] = useState(false);
  const submit = async (event: FormEvent<HTMLFormElement>) => {
    const [now, next] = [textIn(event, "password"), textIn(event, "new")];
    const went = await asking.ask(() => security.changePassword(now, next));
    if (went) {
      setIsOpen(false);
      show({ text: "Your password is changed. You are signed out everywhere else." });
    }
    return went;
  };
  return (
    <Row title="Password" detail="A new one signs you out everywhere else." button={!isOpen && <Button onClick={() => setIsOpen(true)}>Change password</Button>}>
      {isOpen && (
        <Asking label="Change password" onSubmit={submit} onCancel={() => setIsOpen(false)} asking={asking}>
          {/* Tells a password manager whose password this is. */}
          <input type="email" autoComplete="username" value={actor.email ?? ""} readOnly hidden />
          <CurrentPassword />
          <Field label={`New password, at least ${SHORTEST_PASSWORD} characters`}>
            {(control) => <input {...control} name="new" type="password" autoComplete="new-password" minLength={SHORTEST_PASSWORD} required />}
          </Field>
        </Asking>
      )}
    </Row>
  );
}

function TwoStep() {
  const { actor, twoStep, refresh } = useSession();
  const security = securityOf(actor.id);
  const { show } = useToasts();
  const asking = useAsking();
  const [setup, setSetup] = useState<{ readonly secret: string; readonly address: string } | null>(null);
  const [recovery, setRecovery] = useState<readonly string[] | null>(null);
  const [isTurningOff, setIsTurningOff] = useState(false);

  const start = () => void asking.ask(async () => setSetup(await security.newSecret()));
  const turnOn = async (event: FormEvent<HTMLFormElement>) => {
    if (!setup) return false;
    const [password, code] = [textIn(event, "password"), textIn(event, "code")];
    return asking.ask(async () => {
      setRecovery(await security.turnOnCodes(password, setup.secret, code));
      setSetup(null);
      refresh();
    });
  };
  const turnOff = async (event: FormEvent<HTMLFormElement>) => {
    const [password, code] = [textIn(event, "password"), textIn(event, "code")];
    const went = await asking.ask(() => security.turnOffCodes(password, code));
    if (went) {
      setIsTurningOff(false);
      refresh();
      show({ text: "You will no longer be asked for a code." });
    }
    return went;
  };

  const button =
    setup || recovery || isTurningOff ? null : twoStep ? (
      <Button onClick={() => setIsTurningOff(true)}>Turn off</Button>
    ) : (
      <Button onClick={start} disabled={asking.busy}>Turn on</Button>
    );
  return (
    <Row title="Codes from an authenticator app" detail={twoStep ? "On. Signing in asks for a code too." : "Off. With it, a stolen password is not enough to get in."} button={button}>
      {recovery ? (
        <RecoveryCodes codes={recovery} onSaved={() => setRecovery(null)} />
      ) : setup ? (
        <Asking label="Turn on" onSubmit={turnOn} onCancel={() => setSetup(null)} asking={asking}>
          <p className="text-pretty text-muted">Scan this with your authenticator app, or type the key into it.</p>
          <QrCode text={setup.address} />
          <p className="figures break-all">{setup.secret.replace(/.{4}(?=.)/g, "$& ")}</p>
          <Field label="Code the app shows now">
            {(control) => <input {...control} name="code" inputMode="numeric" autoComplete="one-time-code" required />}
          </Field>
          <CurrentPassword />
        </Asking>
      ) : isTurningOff ? (
        <Asking label="Turn off" onSubmit={turnOff} onCancel={() => setIsTurningOff(false)} asking={asking}>
          <Field label="Code from the app, or a recovery code">
            {(control) => <input {...control} name="code" autoComplete="one-time-code" maxLength={24} required />}
          </Field>
          <CurrentPassword />
        </Asking>
      ) : (
        asking.problem && <Trouble problem={asking.problem} />
      )}
    </Row>
  );
}

/** Dark on white in both themes: some cameras cannot read the reverse. */
function QrCode({ text }: { readonly text: string }) {
  const { data, size } = useMemo(() => encode(text, { ecc: "M", border: 3 }), [text]);
  const path = data.flatMap((line, y) => line.flatMap((isDark, x) => (isDark ? [`M${x} ${y}h1v1h-1z`] : []))).join("");
  return (
    <svg role="img" aria-label="QR code for your authenticator app" viewBox={`0 0 ${size} ${size}`} shapeRendering="crispEdges" className="size-44 rounded-lg border bg-white">
      <path d={path} fill="black" />
    </svg>
  );
}

function RecoveryCodes({ codes, onSaved }: { readonly codes: readonly string[]; readonly onSaved: () => void }) {
  const { show } = useToasts();
  const copy = () =>
    navigator.clipboard.writeText(codes.join("\n")).then(
      () => show({ text: "Recovery codes copied" }),
      () => show({ text: "They could not be copied. Write them down instead.", tone: "problem" }),
    );
  return (
    <div role="status">
      <p className="text-pretty">Codes are on. Keep these somewhere safe: each lets you in once if you lose your phone, and they are not shown again.</p>
      <ul className="figures my-4 grid grid-cols-1 gap-y-1.5 rounded-xl border p-4 min-[24rem]:grid-cols-2">
        {codes.map((code) => (
          <li key={code}>{code}</li>
        ))}
      </ul>
      <div className="flex gap-2">
        <Button variant="primary" onClick={onSaved}>I have saved them</Button>
        <Button onClick={copy}>Copy</Button>
      </div>
    </div>
  );
}
