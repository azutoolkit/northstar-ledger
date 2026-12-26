import type { ReactNode } from "react";
import { Money } from "./money";
import type { Owing } from "./owing";

/** What is open with one vendor or customer, at the top of their page. */
interface StandingProps {
  readonly owing: Owing;
  /** Says what goes the other way, where there is something. */
  readonly other: (credit: ReactNode) => ReactNode;
  readonly children: ReactNode;
}

export function Standing({ owing: { owed, late, credit }, other, children }: StandingProps) {
  return (
    <div className="px-3">
      <Money amount={owed} className="text-figure font-medium" />
      <p className="mt-1 text-muted">
        {children}
        {late > 0 && <span className="text-stop">, {late === owed ? "all" : <Money amount={late} />} of it late</span>}
        {credit > 0 && <>. {other(<Money amount={credit} />)}</>}
      </p>
    </div>
  );
}
