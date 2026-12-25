"use client";

import { type FormEvent, useId, useState } from "react";
import { useLedger } from "@/data/use-ledger";
import type { PolicySettings } from "@/ledger/books";
import { formatMoney, parseMoney } from "@/ledger/money";
import { Button } from "@/ui/button";
import { Field, Switch } from "@/ui/field";
import { useToasts } from "@/ui/toast";
import { useSession } from "@/data/session";
import { CodeField } from "@/features/shared/code-field";
import { Group } from "@/features/shared/group";

interface PolicyProps {
  readonly policy: PolicySettings;
  readonly isOwner: boolean;
}

const SWITCHES = [
  { name: "autoPost", label: "Post bills", detail: "When the evidence is complete and the amount is under your limit. Everything else waits in the queue." },
  { name: "autoMatch", label: "Match bank lines", detail: "When exactly one payment explains an imported line." },
  { name: "sendReminders", label: "Send reminders", detail: "To customers 3, 14 and 30 days after an invoice was due, and to approvers about bills that have waited two days." },
] as const satisfies readonly { name: keyof PolicySettings; label: string; detail: string }[];

type SwitchName = (typeof SWITCHES)[number]["name"];

interface SwitchesProps extends PolicyProps {
  /** What to say under each, when it is not what the switch is for. */
  readonly details?: Readonly<Record<SwitchName, string>>;
}

/** What may happen without a person. */
export function Switches({ policy, isOwner, details }: SwitchesProps) {
  const { run } = useLedger();
  const { show } = useToasts();
  const id = useId();
  const turn = (changes: Partial<PolicySettings>) => {
    const result = run({ type: "change_policy", changes });
    if (!result.ok) show({ text: result.error.message, tone: "problem" });
  };
  return (
    <>
      <ul>
        {SWITCHES.map(({ name, label, detail }) => (
          <li key={name} className="border-b py-2.5 last:border-b-0">
            <Switch
              label={label}
              checked={policy[name]}
              disabled={!isOwner}
              aria-describedby={`${id}-${name}`}
              onChange={(event) => turn({ [name]: event.target.checked })}
              className="px-3"
            />
            <p id={`${id}-${name}`} className="max-w-xl px-3 pb-1 text-pretty text-muted">{details?.[name] ?? detail}</p>
          </li>
        ))}
      </ul>
      {!isOwner && <p className="mt-3 px-3 text-muted">Only an owner can change these.</p>}
    </>
  );
}

export function Automation(props: PolicyProps) {
  return (
    <Group title="Without asking anyone">
      <Switches {...props} />
    </Group>
  );
}

/** "8.25" is 825 hundredths of a percent. Null when it is no percentage. */
function parsePercent(text: string): number | null {
  const match = /^(\d{1,3})(?:\.(\d{1,2}))?$/.exec(text.trim().replace(/%$/, ""));
  if (!match?.[1]) return null;
  const value = Number(match[1]) * 100 + Number((match[2] ?? "").padEnd(2, "0"));
  return value <= 10_000 ? value : null;
}

/** Zero is a limit too: then nothing passes. */
const parseLimit = (text: string) => (/^0+(\.0{1,2})?$/.test(text.trim()) ? 0 : parseMoney(text));
const formatPercent = (bps: number): string => String(bps / 100);

export function Limits({ policy, isOwner }: PolicyProps) {
  const { run } = useLedger();
  const { show } = useToasts();
  const [typed, setTyped] = useState({
    autoLimit: formatMoney(policy.autoLimit), dualApprovalAbove: formatMoney(policy.dualApprovalAbove),
    minConfidence: String(policy.minConfidence), salesTaxBps: formatPercent(policy.salesTaxBps),
  });
  const { twoStep } = useSession();
  const [code, setCode] = useState("");
  const [tried, setTried] = useState(false);

  const read = {
    autoLimit: parseLimit(typed.autoLimit),
    dualApprovalAbove: parseLimit(typed.dualApprovalAbove),
    minConfidence: /^\d{1,3}$/.test(typed.minConfidence.trim()) && Number(typed.minConfidence) >= 50 && Number(typed.minConfidence) <= 100 ? Number(typed.minConfidence) : null,
    salesTaxBps: parsePercent(typed.salesTaxBps),
  };
  const names = ["autoLimit", "dualApprovalAbove", "minConfidence", "salesTaxBps"] as const;
  const changed = names.filter((name) => read[name] !== policy[name]);

  /** Up to this limit, one person alone lets money leave. */
  const needsCode = twoStep && changed.includes("dualApprovalAbove");

  const save = (event: FormEvent) => {
    event.preventDefault();
    setTried(true);
    if (names.some((name) => read[name] === null)) return;
    const result = run({ type: "change_policy", changes: Object.fromEntries(changed.map((name) => [name, read[name]])) }, needsCode ? code.trim() : undefined);
    setCode("");
    show(result.ok ? { text: "Limits saved" } : { text: result.error.message, tone: "problem" });
  };

  const field = (name: (typeof names)[number], label: string, error: string) => (
    <Field label={label} error={tried && read[name] === null ? error : undefined}>
      {({ className, ...control }) => (
        <input
          {...control} inputMode="decimal" autoComplete="off" disabled={!isOwner} value={typed[name]}
          onChange={(event) => setTyped({ ...typed, [name]: event.target.value })} className={`${className} figures disabled:text-muted`}
        />
      )}
    </Field>
  );

  return (
    <Group title="Limits">
      <form onSubmit={save} className="px-3">
        <div className="grid gap-x-6 gap-y-5 sm:grid-cols-2">
          {field("autoLimit", "Post without a person up to", "Enter an amount like 1,000.00")}
          {field("minConfidence", "Least score to post without a person", "A whole number from 50 to 100")}
          {field("dualApprovalAbove", "Two people must approve above", "Enter an amount like 10,000.00")}
          {field("salesTaxBps", "Sales tax on new invoices, in percent", "A percentage like 8.25")}
        </div>
        {isOwner && changed.length > 0 && (
          <div className="mt-5 flex flex-wrap items-end justify-end gap-4">
            {needsCode && <CodeField value={code} onChange={setCode} />}
            <Button type="submit" variant="primary" disabled={needsCode && code.trim() === ""}>Save limits</Button>
          </div>
        )}
      </form>
    </Group>
  );
}
