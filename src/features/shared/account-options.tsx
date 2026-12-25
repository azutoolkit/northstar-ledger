import { type AccountCode, type Chart, accountName, findAccount } from "@/ledger/accounts";

interface AccountOptionsProps {
  readonly accounts: Chart;
  /** Every account of the company. With `chosen`, one that can no longer be chosen still shows what it is. */
  readonly all?: Chart;
  readonly chosen?: AccountCode | "" | undefined;
}

/** The options of a list of accounts, by number. */
export function AccountOptions({ accounts, all = accounts, chosen }: AccountOptionsProps) {
  return (
    <>
      {chosen && !findAccount(accounts, chosen) && <option value={chosen} disabled>{chosen} {accountName(all, chosen)} (choose another)</option>}
      {accounts.map(({ code, name }) => <option key={code} value={code}>{code} {name}</option>)}
    </>
  );
}
