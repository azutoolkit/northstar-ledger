"use client";

import { useMemo } from "react";
import { compactMoney, shortMonth } from "@/features/shared/format";
import { Money } from "@/features/shared/money";
import { type MonthActivity, resultOf, revenueOf, spendingOf } from "@/ledger/activity";
import { monthName } from "@/ledger/calendar";
import { type Cents, ZERO, formatMoney } from "@/ledger/money";
import { cx } from "@/ui/cx";
import { Chart, Plot } from "./plot";
import { type Scale, scaleFor } from "./scale";

const SERIES = [
  { name: "Revenue", of: revenueOf, color: "bg-earned" },
  { name: "Spending", of: spendingOf, color: "bg-spent" },
] as const;

export function MonthChart({ months }: { readonly months: readonly MonthActivity[] }) {
  const scale = useMemo(() => scaleFor(months.flatMap((month) => SERIES.map(({ of }) => of(month)))), [months]);
  return (
    <Chart
      title="Month by month"
      summary={
        <>
          <p>Stock and equipment are not in the spending. The books keep them as things the company owns.</p>
          <ul className="mt-3 flex gap-5">
            {SERIES.map(({ name, color }) => (
              <li key={name} className="flex items-center gap-2">
                <span aria-hidden className={cx("size-2.5 rounded-xs", color)} />
                {name}
              </li>
            ))}
          </ul>
        </>
      }
      table={<MonthTable months={months} />}
    >
      <Plot
        label="Revenue and spending by month"
        scale={scale}
        count={months.length}
        layout="bands"
        say={(index) => {
          const month = months[index];
          return month ? `${monthName(month.start)}: revenue ${formatMoney(revenueOf(month))}, spending ${formatMoney(spendingOf(month))}` : "";
        }}
        tooltip={(index) => {
          const month = months[index];
          return month && <MonthTooltip month={month} />;
        }}
      >
        {(active) => (
          <div className="absolute inset-0 flex">
            {months.map((month, index) => (
              <div key={month.start} className={cx("relative flex flex-1 justify-center gap-0.5 rounded-sm px-1 transition", active === index && "bg-hover")}>
                {SERIES.map(({ name, of, color }) => (
                  <Bar key={name} amount={of(month)} scale={scale} color={color} />
                ))}
              </div>
            ))}
          </div>
        )}
      </Plot>
      <div aria-hidden className="mt-2 flex pl-12 text-center text-xs">
        {months.map((month) => (
          <div key={month.start} className="flex-1">
            <p>{shortMonth(month.start)}</p>
            <p className="text-muted tabular-nums">{signed(resultOf(month))}</p>
          </div>
        ))}
      </div>
    </Chart>
  );
}

const signed = (amount: Cents): string => `${amount > 0 ? "+" : ""}${compactMoney(amount)}`;

function Bar({ amount, scale, color }: { readonly amount: Cents; readonly scale: Scale; readonly color: string }) {
  const from = scale.heightOf(ZERO);
  const to = scale.heightOf(amount);
  return (
    <span className="relative w-full max-w-6">
      <span
        style={{ bottom: `${Math.min(from, to)}%`, height: `${Math.abs(to - from)}%` }}
        className={cx("absolute inset-x-0", color, amount < 0 ? "rounded-b-sm" : "rounded-t-sm")}
      />
    </span>
  );
}

function MonthTooltip({ month }: { readonly month: MonthActivity }) {
  return (
    <>
      <p className="mb-1 text-muted">{monthName(month.start)}</p>
      {SERIES.map(({ name, of, color }) => (
        <p key={name} className="flex items-center gap-2">
          <span aria-hidden className={cx("h-0.5 w-3", color)} />
          <Money amount={of(month)} className="font-medium" />
          <span className="text-muted">{name}</span>
        </p>
      ))}
      <p className="mt-1 border-t pt-1">
        <Money amount={resultOf(month)} className="font-medium" /> <span className="text-muted">Left over</span>
      </p>
    </>
  );
}

function MonthTable({ months }: { readonly months: readonly MonthActivity[] }) {
  return (
    <table className="w-full text-right">
      <thead className="text-muted">
        <tr className="border-b">
          <th scope="col" className="py-2 text-left font-normal">Month</th>
          <th scope="col" className="py-2 font-normal">Revenue</th>
          <th scope="col" className="py-2 font-normal">Spending</th>
          <th scope="col" className="py-2 font-normal">Left over</th>
        </tr>
      </thead>
      <tbody>
        {months.map((month) => (
          <tr key={month.start} className="border-b last:border-b-0">
            <th scope="row" className="py-2 text-left font-normal">{shortMonth(month.start)}</th>
            <td><Money amount={revenueOf(month)} /></td>
            <td><Money amount={spendingOf(month)} /></td>
            <td><Money amount={resultOf(month)} /></td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}
