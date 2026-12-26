import Link from "next/link";
import { type CustomerStatement, type StatementLine, lineLabel, runningBalances } from "@/ledger/customer-statement";
import { type Cents, ZERO } from "@/ledger/money";
import { mediumDate, shortDate } from "@/features/shared/format";
import { linkStyle } from "@/features/shared/link-style";
import { Money } from "@/features/shared/money";

const CELL = "px-2 py-2.5 whitespace-nowrap text-right last:pr-3 align-top";
/** On a phone the date is under what happened instead. */
const WIDE = "hidden @lg:table-cell print:table-cell";
const NARROW = "@lg:hidden print:hidden";

/** What was owed before, every change with what was owed after it, and the end. */
export function AccountLines({ statement }: { readonly statement: CustomerStatement }) {
  const balances = runningBalances(statement);
  return (
    <div className="@container mt-6">
      <table className="w-full">
        <thead className="text-muted">
          <tr className="border-b">
            <th scope="col" className={`${WIDE} w-40 px-3 py-2 text-left font-normal`}>Date</th>
            <th scope="col" className="px-3 py-2 text-left font-normal">What</th>
            <th scope="col" className={`${CELL} font-normal`}>Amount</th>
            <th scope="col" className={`${CELL} font-normal`}>Owed</th>
          </tr>
        </thead>
        <tbody>
          <End label="Owed before" amount={statement.before} />
          {statement.lines.map((line, index) => <Line key={`${line.invoiceId}-${line.kind}-${index}`} line={line} balance={balances[index] ?? ZERO} />)}
          <End label="Owed after" amount={statement.after} isLast />
        </tbody>
      </table>
    </div>
  );
}

function Line({ line, balance }: { readonly line: StatementLine; readonly balance: Cents }) {
  const isBilled = (line.kind === "INVOICE" || line.kind === "OPENING") && !line.undone;
  return (
    <tr className="border-b">
      <td className={`${WIDE} px-3 py-2.5 align-top whitespace-nowrap text-muted`}>{mediumDate(line.on)}</td>
      <th scope="row" className="px-3 py-2.5 text-left font-normal">
        <Link href={`/invoices?invoice=${encodeURIComponent(line.invoiceId)}`} className={`${linkStyle} print:no-underline`}>{lineLabel(line)}</Link>
        <span className="block text-muted">
          <span className={NARROW}>{shortDate(line.on)}{isBilled && ", "}</span>
          {isBilled && `due ${shortDate(line.dueDate)}`}
        </span>
      </th>
      <td className={CELL}><Money amount={line.amount} /></td>
      <td className={CELL}><Money amount={balance} /></td>
    </tr>
  );
}

function End({ label, amount, isLast = false }: { readonly label: string; readonly amount: Cents; readonly isLast?: boolean }) {
  return (
    <tr className={isLast ? "border-b-2 border-line-strong text-base font-semibold" : "border-b text-muted"}>
      <td className={WIDE} />
      <th scope="row" className={`px-3 py-2.5 text-left ${isLast ? "font-semibold" : "font-normal"}`}>{label}</th>
      <td />
      <td className={CELL}><Money amount={amount} /></td>
    </tr>
  );
}
