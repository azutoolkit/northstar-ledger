"use client";

import { ON_SERVER, useSampleSession } from "@/data/sample-session";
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

const firstName = (name: string): string => name.split(" ")[0] ?? name;

export function SampleMenu({ onDone }: { readonly onDone: () => void }) {
  const { actor, humans, actAs, outage, setOutage, client } = useSampleSession();
  const { reload } = useLedger();
  const { show } = useToasts();
  const [theme, setTheme] = useTheme();

  const reset = () => {
    client.reset();
    reload();
    show({ text: "The sample company is back to how it started." });
    onDone();
  };

  return (
    <div className="space-y-3 p-1.5">
      <p className="px-1 text-pretty text-muted">
        This company is made up. {ON_SERVER ? "Your copy is on the server, and only this browser can open it." : "Your changes stay in this browser."}
      </p>
      <div>
        <p className="mb-1.5 px-1 text-muted">Acting as</p>
        <Segmented label="Acting as" value={actor.id} options={humans.map(({ id, name }) => ({ value: id, label: firstName(name) }))} onChange={actAs} />
      </div>
      <div>
        <p className="mb-1.5 px-1 text-muted">Theme</p>
        <Segmented label="Theme" value={theme} options={THEMES} onChange={setTheme} />
      </div>
      <Switch label="Simulate an outage" checked={outage} onChange={(event) => setOutage(event.target.checked)} className="-mx-1" />
      <Button onClick={reset} className="w-full">
        Reset sample data
      </Button>
    </div>
  );
}
