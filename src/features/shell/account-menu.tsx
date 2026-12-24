"use client";

import Link from "next/link";
import { accounts } from "@/data/accounts";
import { ON_SERVER, type Session, useSession } from "@/data/session";
import { useLedger } from "@/data/use-ledger";
import { Button } from "@/ui/button";
import { Segmented, Switch } from "@/ui/field";
import { type Theme, useTheme } from "@/ui/theme";
import { useToasts } from "@/ui/toast";

const THEMES = [
  { value: "system", label: "Auto" },
  { value: "light", label: "Light" },
  { value: "dark", label: "Dark" },
] as const satisfies readonly { value: Theme; label: string }[];

const placeStyle = "flex h-9 flex-1 items-center justify-center rounded-lg border border-line-strong bg-surface font-medium transition hover:bg-selected";

const firstName = (name: string): string => name.split(" ")[0] ?? name;

export function AccountMenu({ onDone }: { readonly onDone: () => void }) {
  const { actor, sample } = useSession();
  const { show } = useToasts();
  const [theme, setTheme] = useTheme();

  const signOut = async () => {
    try {
      await accounts.signOut();
      location.replace("/sign-in");
    } catch {
      show({ text: "You are still signed in. The server could not be reached.", tone: "problem" });
    }
  };

  return (
    <div className="space-y-3 p-1.5">
      {sample ? <SampleSettings actorId={actor.id} sample={sample} onDone={onDone} /> : <p className="truncate px-1 text-muted">{actor.email}</p>}
      <div>
        <p className="mb-1.5 px-1 text-muted">Theme</p>
        <Segmented label="Theme" value={theme} options={THEMES} onChange={setTheme} />
      </div>
      <div className="flex flex-wrap gap-2">
        <Link href="/reports" onClick={onDone} className={`md:hidden ${placeStyle}`}>
          Reports
        </Link>
        <Link href="/close" onClick={onDone} className={`md:hidden ${placeStyle}`}>
          Close a month
        </Link>
        <Link href="/settings" onClick={onDone} className={placeStyle}>
          Settings
        </Link>
      </div>
      {ON_SERVER && (
        <Button onClick={signOut} className="w-full">
          {sample ? "Leave the sample" : "Sign out"}
        </Button>
      )}
    </div>
  );
}

interface SampleSettingsProps {
  readonly actorId: string;
  readonly sample: NonNullable<Session["sample"]>;
  readonly onDone: () => void;
}

function SampleSettings({ actorId, sample, onDone }: SampleSettingsProps) {
  const { reload } = useLedger();
  const { show } = useToasts();

  const reset = async () => {
    try {
      await sample.reset();
      reload();
      show({ text: "The sample company is back to how it started." });
      onDone();
    } catch {
      show({ text: "Nothing was reset. The server could not be reached.", tone: "problem" });
    }
  };

  return (
    <>
      <p className="px-1 text-pretty text-muted">
        This company is made up. {ON_SERVER ? "Your copy is on the server, and only this browser can open it." : "Your changes stay in this browser."}
      </p>
      <div>
        <p className="mb-1.5 px-1 text-muted">Acting as</p>
        <Segmented label="Acting as" value={actorId} options={sample.players.map(({ id, name }) => ({ value: id, label: firstName(name) }))} onChange={sample.actAs} />
      </div>
      <Switch label="Simulate an outage" checked={sample.outage} onChange={(event) => sample.setOutage(event.target.checked)} className="-mx-1" />
      <Button onClick={reset} className="w-full">
        Reset sample data
      </Button>
    </>
  );
}
