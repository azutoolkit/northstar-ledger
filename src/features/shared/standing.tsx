import type { ReactNode } from "react";
import { Money } from "./money";
import type { Owing } from "./owing";

/** What is open with one vendor or customer, at the top of their page. */
export function Standing({ owing: { owed, late, credit }, children }: { readonly owing: Owing; readonly children: ReactNode }) {
  return (
    <div className="px-3">
      <Money amount={owed} className="text-figure font-medium" />
      <p className="mt-1 text-muted">
        {children}
        {late > 0 && <span className="text-stop">, {late === owed ? "all" : <Money amount={late} />} of it late</span>}
        {credit > 0 && <>. They owe you <Money amount={credit} /> in credits</>}
      </p>
    </div>
  );
}
