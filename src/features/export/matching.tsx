import type { AccountRow, ExportState, OutsideAccount } from "@/data/exports";
import { ACCOUNTS, type AccountCode, accountOf } from "@/ledger/accounts";
import { isResult } from "@/ledger/export";
import { type Cents, cents, formatMoney } from "@/ledger/money";

/** What somebody chose on this page and did not save yet. */
export type Draft = Readonly<Partial<Record<AccountCode, string>>>;

/** Where an account goes: what was chosen here, what is saved, or what seems right. Empty when nothing does. */
export const chosenFor = ({ account, outsideId, suggestedId }: AccountRow, draft: Draft, choices: readonly OutsideAccount[]): string => {
  const id = draft[account] ?? outsideId ?? suggestedId ?? "";
  // One that is gone there, or cannot be used any more, has to be chosen anew.
  return choices.some((choice) => choice.id === id && !choice.barred) ? id : "";
};

const PARTS = [
  { title: "What the company has and owes", codes: ACCOUNTS.map(({ code }) => code).filter((code) => !isResult(code)) },
  { title: "Revenue and spending", codes: ACCOUNTS.map(({ code }) => code).filter(isResult) },
] as const;

interface MatchingProps {
  readonly state: ExportState;
  readonly draft: Draft;
  readonly onChoose: (account: AccountCode, id: string) => void;
  /** What each has to hold there before the first entry. */
  readonly balances?: Readonly<Record<AccountCode, Cents>> | undefined;
  readonly name: string;
}

export function Matching({ state: { accounts, choices }, draft, onChoose, balances, name }: MatchingProps) {
  const rows = new Map(accounts.map((row) => [row.account, row]));
  return PARTS.map(({ title, codes }) => {
    const offered = choices.filter(({ category }) => (category === "Revenue" || category === "Expense") === isResult(codes[0] ?? "1010"));
    return (
      <fieldset key={title} className="mt-6 first-of-type:mt-0">
        <legend className="mb-1 px-3 text-muted">{title}</legend>
        <ul className="divide-y border-y">
          {codes.map((code) => {
            const row = rows.get(code) ?? { account: code };
            const chosen = chosenFor(row, draft, choices);
            return (
              <li key={code} className="grid items-center gap-x-4 gap-y-2 px-3 py-2.5 sm:grid-cols-[minmax(0,1fr)_auto_minmax(0,18rem)]">
                <label htmlFor={`account-${code}`} className="min-w-0">
                  {accountOf(code).name} <span className="figures text-muted">{code}</span>
                </label>
                <p className="figures text-muted sm:text-right">{balances && sideOf(balances[code])}</p>
                <select
                  id={`account-${code}`}
                  value={chosen}
                  onChange={(event) => onChoose(code, event.target.value)}
                  className={`h-9 w-full min-w-0 rounded-lg border bg-canvas px-3 transition hover:border-muted ${chosen ? "border-line-strong" : "border-accent"}`}
                >
                  <option value="" disabled>Choose in {name}</option>
                  {offered.map(({ id, name: called, code: number, barred }) => (
                    <option key={id} value={id} disabled={Boolean(barred)}>
                      {[number, called].filter(Boolean).join(" ")}{barred ? `: ${barred}` : ""}
                    </option>
                  ))}
                </select>
              </li>
            );
          })}
        </ul>
      </fieldset>
    );
  });
}

const sideOf = (amount: Cents): string => (amount === 0 ? "0.00" : `${formatMoney(cents(Math.abs(amount)))} ${amount > 0 ? "debit" : "credit"}`);
