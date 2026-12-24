import { useCallback, useEffect, useState } from "react";
import { AccountRefused, type SharedInvoice, sharedInvoices } from "@/data/accounts";
import type { Service } from "@/ledger/payouts";

/** Where the link of an invoice waits while its customer is at the service. Services never see it. */
const KEPT = "northstar-paying";

/** How long after coming back to ask again, in seconds. What takes longer than all of this, the server finds out by itself. */
const PAUSES = [0, 1, 2, 3, 5, 5, 10, 15, 20] as const;

export interface Arrival {
  readonly token: string;
  /** They come from a service, and say they paid there. */
  readonly hasPaid: boolean;
}

/** What the address says. The link is put back into it, so reloading works. */
export function arrive(): Arrival {
  const hasPaid = new URLSearchParams(location.search).has("paid");
  const inAddress = location.hash.slice(1);
  if (inAddress) return { token: inAddress, hasPaid };
  const token = sessionStorage.getItem(KEPT) ?? "";
  sessionStorage.removeItem(KEPT);
  if (token) history.replaceState(null, "", `#${token}`);
  return { token, hasPaid };
}

const wait = (seconds: number): Promise<void> => new Promise((done) => setTimeout(done, seconds * 1000));

export type Paying = "no" | "leaving" | "confirming" | "late" | "paid";

/** Going to a service to pay, and what became of it. */
export function usePaying(arrival: Arrival | null, onChange: (shared: SharedInvoice) => void) {
  const [state, setState] = useState<Paying>("no");
  const [problem, setProblem] = useState<string | null>(null);

  useEffect(() => {
    if (!arrival?.hasPaid || !arrival.token) return;
    let isHere = true;
    const ask = async (): Promise<void> => {
      setState("confirming");
      for (const pause of PAUSES) {
        await wait(pause);
        if (!isHere) return;
        const shared = await sharedInvoices.confirm(arrival.token).catch(() => null);
        if (!isHere) return;
        if (!shared || shared.paper.due > 0) continue;
        onChange(shared);
        return setState("paid");
      }
      setState("late");
    };
    void ask();
    return () => void (isHere = false);
  }, [arrival, onChange]);

  // Going back in the browser shows this page as it was left.
  useEffect(() => {
    const comeBack = (event: PageTransitionEvent) => event.persisted && setState("no");
    addEventListener("pageshow", comeBack);
    return () => removeEventListener("pageshow", comeBack);
  }, []);

  const pay = useCallback(async (token: string, service: Service): Promise<void> => {
    setProblem(null);
    setState("leaving");
    try {
      const address = await sharedInvoices.pay(token, service);
      sessionStorage.setItem(KEPT, token);
      location.assign(address);
    } catch (error) {
      setState("no");
      setProblem(error instanceof AccountRefused ? error.message : "This did not work. Check your connection, then try again.");
    }
  }, []);

  return { state, problem, pay };
}
