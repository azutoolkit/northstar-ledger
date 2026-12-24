"use client";

import { type KeyboardEvent, type PointerEvent, type ReactNode, useState } from "react";
import { compactMoney } from "@/features/shared/format";
import { Button } from "@/ui/button";
import { Group } from "@/features/shared/group";
import type { Scale } from "./scale";

interface ChartProps {
  readonly title: string;
  readonly summary: ReactNode;
  readonly table: ReactNode;
  readonly children: ReactNode;
}

/** A chart, or the same numbers as a table. */
export function Chart({ title, summary, table, children }: ChartProps) {
  const [asTable, setAsTable] = useState(false);
  return (
    <Group
      title={title}
      aside={
        <Button variant="ghost" onClick={() => setAsTable(!asTable)}>
          {asTable ? "Show the chart" : "Show as a table"}
        </Button>
      }
    >
      <div className="px-3">
        <div className="mb-6 text-pretty text-muted">{summary}</div>
        {asTable ? table : children}
      </div>
    </Group>
  );
}

interface PlotProps {
  readonly label: string;
  readonly scale: Scale;
  readonly count: number;
  /** Points reach from edge to edge. Bands each have their share of the width. */
  readonly layout: "points" | "bands";
  /** One place in words. */
  readonly say: (index: number) => string;
  readonly tooltip: (index: number) => ReactNode;
  readonly children: (active: number | null) => ReactNode;
}

const STEPS: Readonly<Record<string, number>> = { ArrowLeft: -1, ArrowDown: -1, ArrowRight: 1, ArrowUp: 1, Home: -Infinity, End: Infinity };

/**
 * The frame of a chart: amounts on the left, and a cursor that follows the pointer or the arrow keys. For a screen
 * reader it is a slider that says what is under it.
 */
export function Plot({ label, scale, count, layout, say, tooltip, children }: PlotProps) {
  const [active, setActive] = useState<number | null>(null);
  const [last, setLast] = useState(0);
  const chosen = Math.min(active ?? last, count - 1);
  const place = layout === "points" ? (chosen / Math.max(count - 1, 1)) * 100 : ((chosen + 0.5) / count) * 100;

  const choose = (index: number) => {
    const next = Math.max(0, Math.min(count - 1, index));
    setActive(next);
    setLast(next);
  };
  const follow = (event: PointerEvent<HTMLDivElement>) => {
    const { left, width } = event.currentTarget.getBoundingClientRect();
    const share = (event.clientX - left) / width;
    choose(layout === "points" ? Math.round(share * (count - 1)) : Math.floor(share * count));
  };
  const step = (event: KeyboardEvent) => {
    if (event.key === "Escape") return setActive(null);
    const by = STEPS[event.key];
    if (by === undefined) return;
    event.preventDefault();
    choose(chosen + by);
  };

  return (
    <div className="flex h-52">
      <div aria-hidden className="relative w-12 shrink-0">
        {scale.ticks.map((tick) => (
          <span key={tick} style={{ bottom: `${scale.heightOf(tick)}%` }} className="absolute right-3 translate-y-1/2 text-xs text-muted tabular-nums">
            {compactMoney(tick)}
          </span>
        ))}
      </div>
      <div
        role="slider"
        tabIndex={0}
        aria-label={label}
        aria-valuemin={1}
        aria-valuemax={count}
        aria-valuenow={chosen + 1}
        aria-valuetext={say(chosen)}
        onPointerMove={follow}
        onPointerDown={follow}
        onPointerLeave={() => setActive(null)}
        onFocus={() => active === null && choose(last)}
        onBlur={() => setActive(null)}
        onKeyDown={step}
        className="relative min-w-0 flex-1 touch-pan-y rounded-sm outline-offset-4"
      >
        {scale.ticks.map((tick) => (
          <span key={tick} style={{ bottom: `${scale.heightOf(tick)}%` }} className={`absolute inset-x-0 h-px ${tick === 0 ? "bg-line-strong" : "bg-line"}`} />
        ))}
        {children(active)}
        {active !== null && (
          <div
            style={{ left: `${place}%`, transform: `translateX(-${place}%)` }}
            className="pointer-events-none absolute bottom-full z-10 mb-2 w-max max-w-64 rounded-lg border border-line-strong bg-raised px-3 py-2 text-xs"
          >
            {tooltip(chosen)}
          </div>
        )}
      </div>
    </div>
  );
}
