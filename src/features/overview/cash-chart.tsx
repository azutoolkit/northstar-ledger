"use client";

import { useMemo } from "react";
import { longDate, plural, shortDate } from "@/features/shared/format";
import { Money } from "@/features/shared/money";
import type { CashAhead, CashOnDay } from "@/ledger/forecast";
import { ZERO, formatMoney } from "@/ledger/money";
import { Chart, Plot } from "./plot";
import { type Scale, scaleFor } from "./scale";

/** Cash moves on the day it moves and rests in between, so the line goes in steps. */
function stepsOf(days: readonly CashOnDay[], { heightOf }: Scale): string {
  const across = (index: number): number => (index / (days.length - 1)) * 100;
  return days.map(({ balance }, index) => (index === 0 ? `M0 ${100 - heightOf(balance)}` : `H${across(index)}V${100 - heightOf(balance)}`)).join("");
}

/** At most this many movements are named in one tooltip. */
const NAMED = 4;

export function CashChart({ ahead }: { readonly ahead: CashAhead }) {
  const { days, last, lowest, late, undecided } = ahead;
  const scale = useMemo(() => scaleFor(days.map(({ balance }) => balance)), [days]);
  const line = stepsOf(days, scale);
  const zero = 100 - scale.heightOf(ZERO);
  const dayAt = (index: number): CashOnDay => days[index] ?? last;

  return (
    <Chart
      title="Cash in the next 30 days"
      summary={
        <>
          <p>
            <Money amount={last.balance} className="text-ink" /> on {longDate(last.on)} if everybody pays on time. Lowest: <Money amount={lowest.balance} className={lowest.balance < 0 ? "text-stop" : "text-ink"} /> on {shortDate(lowest.on)}.
          </p>
          {(late > 0 || undecided > 0) && (
            <p className="mt-1">
              Not counted: {[late > 0 && `${formatMoney(late)} customers are late with`, undecided > 0 && `${formatMoney(undecided)} in bills nobody has decided on`].filter(Boolean).join(", and ")}.
            </p>
          )}
        </>
      }
      table={<CashTable days={days} />}
    >
      <Plot
        label="Cash by day"
        scale={scale}
        count={days.length}
        layout="points"
        say={(index) => `${longDate(dayAt(index).on)}: ${formatMoney(dayAt(index).balance)}`}
        tooltip={(index) => <DayTooltip day={dayAt(index)} />}
      >
        {(active) => (
          <>
            <svg aria-hidden viewBox="0 0 100 100" preserveAspectRatio="none" className="absolute inset-0 size-full overflow-visible">
              <path d={`${line}V${zero}H0Z`} className="fill-ink opacity-5" />
              <path d={line} fill="none" vectorEffect="non-scaling-stroke" strokeWidth="2" strokeLinejoin="round" className="stroke-ink" />
            </svg>
            {active !== null && (
              <>
                <span style={{ left: `${(active / (days.length - 1)) * 100}%` }} className="absolute inset-y-0 w-px bg-line-strong" />
                <span
                  style={{ left: `${(active / (days.length - 1)) * 100}%`, bottom: `${scale.heightOf(dayAt(active).balance)}%` }}
                  className="absolute size-2.5 -translate-x-1/2 translate-y-1/2 rounded-full bg-ink ring-2 ring-canvas"
                />
              </>
            )}
          </>
        )}
      </Plot>
      <div aria-hidden className="mt-2 flex justify-between pl-12 text-xs text-muted">
        {days.filter((_, index) => index % 10 === 0).map(({ on }, index) => (
          <span key={on}>{index === 0 ? "Today" : shortDate(on)}</span>
        ))}
      </div>
    </Chart>
  );
}

function DayTooltip({ day }: { readonly day: CashOnDay }) {
  const { on, balance, movements } = day;
  return (
    <>
      <p className="text-muted">{shortDate(on)}</p>
      <Money amount={balance} className="text-sm font-medium" />
      {movements.slice(0, NAMED).map(({ id, name, amount }) => (
        <p key={id} className="mt-0.5 flex justify-between gap-4 text-muted">
          <span className="truncate">{name}</span>
          <Money amount={amount} />
        </p>
      ))}
      {movements.length > NAMED && <p className="mt-0.5 text-muted">and {plural(movements.length - NAMED, "other", "others")}</p>}
    </>
  );
}

/** Only the days on which something moves. */
function CashTable({ days }: { readonly days: readonly CashOnDay[] }) {
  const rows = days.filter(({ movements }, index) => index === 0 || movements.length > 0);
  return (
    <table className="w-full">
      <thead className="text-left text-muted">
        <tr className="border-b">
          <th scope="col" className="py-2 font-normal">Day</th>
          <th scope="col" className="py-2 font-normal">What moves</th>
          <th scope="col" className="py-2 text-right font-normal">Cash after</th>
        </tr>
      </thead>
      <tbody>
        {rows.map(({ on, balance, movements }) => (
          <tr key={on} className="border-b align-top last:border-b-0">
            <th scope="row" className="py-2 pr-4 text-left font-normal whitespace-nowrap">{shortDate(on)}</th>
            <td className="py-2 pr-4 text-muted">
              {movements.length === 0 ? "Nothing" : movements.map(({ id, name, amount }) => <span key={id} className="block">{name} <Money amount={amount} /></span>)}
            </td>
            <td className="py-2 text-right"><Money amount={balance} /></td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}
