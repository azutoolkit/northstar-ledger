import Link from "next/link";
import { fullMonth } from "@/features/shared/format";
import { Group } from "@/features/shared/group";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";
import { type MonthActivity, spendingBy } from "@/ledger/activity";
import { useChart } from "@/data/use-ledger";
import { accountName } from "@/ledger/accounts";
import { ZERO } from "@/ledger/money";

/** What was spent this month and the month before, by account, with the largest of this month first. */
export function Spending({ month, before }: { readonly month: MonthActivity; readonly before: MonthActivity }) {
  const accounts = useChart();
  const now = new Map(spendingBy(month).map(({ account, amount }) => [account, amount]));
  const then = new Map(spendingBy(before).map(({ account, amount }) => [account, amount]));
  const rows = [...new Set([...now.keys(), ...then.keys()])]
    .map((account) => ({ account, name: accountName(accounts, account), now: now.get(account) ?? ZERO, then: then.get(account) ?? ZERO }))
    .sort((a, b) => b.now - a.now || b.then - a.then);
  if (rows.length === 0) return null;
  const most = Math.max(1, ...rows.map((row) => row.now));
  return (
    <Group title="Where the money goes">
      <table className="w-full text-right">
        <thead className="text-muted">
          <tr className="border-b">
            <th scope="col" className="px-3 py-2 text-left font-normal">Account</th>
            <td className="w-1/3 max-sm:hidden" />
            <th scope="col" className="px-3 py-2 font-normal">{fullMonth(month.start)} so far</th>
            <th scope="col" className="px-3 py-2 font-normal">{fullMonth(before.start)}</th>
          </tr>
        </thead>
        <tbody>
          {rows.map(({ account, name, now, then }) => (
            <tr key={account} className="border-b last:border-b-0">
              <th scope="row" className="px-3 py-2.5 text-left font-normal">
                <Link href={`/ledger?account=${account}`} className={linkStyle}>{name}</Link>
              </th>
              <td className="max-sm:hidden">
                <span aria-hidden style={{ width: `${(Math.max(now, 0) / most) * 100}%` }} className="block h-2 rounded-r-sm bg-spent" />
              </td>
              <td className="px-3"><Money amount={now} /></td>
              <td className="px-3 text-muted"><Money amount={then} /></td>
            </tr>
          ))}
        </tbody>
      </table>
    </Group>
  );
}
