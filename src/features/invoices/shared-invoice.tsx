"use client";

import { type ReactNode, useCallback, useEffect, useState } from "react";
import { AccountRefused, type SharedInvoice, sharedInvoices } from "@/data/accounts";
import { Button } from "@/ui/button";
import { saveFile } from "@/ui/save-file";
import { formatMoney } from "@/ledger/money";
import { paperFile, paperTitle } from "@/ledger/paper";
import { SERVICE_NAMES } from "@/ledger/payouts";
import { InvoicePaper } from "./paper";
import { type Arrival, type Paying, arrive, usePaying } from "./paying";

type Looking =
  | { readonly state: "looking" }
  | { readonly state: "gone" | "unreachable"; readonly arrival: Arrival }
  | { readonly state: "good"; readonly arrival: Arrival; readonly shared: SharedInvoice };

/** What somebody with the link of an invoice or a deposit request sees. The token is in the part of the address that browsers never send. */
export function SharedInvoicePage() {
  const [looking, setLooking] = useState<Looking>({ state: "looking" });
  const [problem, setProblem] = useState<string | null>(null);

  const update = useCallback((shared: SharedInvoice) => setLooking((now) => (now.state === "good" ? { ...now, shared } : now)), []);
  const paying = usePaying(looking.state === "good" ? looking.arrival : null, update);

  useEffect(() => {
    const arrival = arrive();
    const seen = arrival.token ? sharedInvoices.look(arrival.token) : Promise.reject(new AccountRefused("link_gone", ""));
    seen.then(
      (shared) => {
        document.title = `${paperTitle(shared.paper)} from ${shared.paper.company}`;
        setLooking({ state: "good", arrival, shared });
      },
      (error: unknown) => setLooking({ state: error instanceof AccountRefused && error.code !== "too_many_attempts" ? "gone" : "unreachable", arrival }),
    );
    // Another link opened in the same tab changes only the part after `#`, which loads nothing by itself.
    const reload = () => location.reload();
    addEventListener("hashchange", reload);
    return () => removeEventListener("hashchange", reload);
  }, []);

  if (looking.state === "looking") return <Note><p role="status" className="text-muted">Opening the page</p></Note>;
  if (looking.state !== "good") {
    // Whoever comes back in another browser than they left has no link there.
    if (looking.arrival.hasPaid && !looking.arrival.token) {
      return (
        <Note>
          <h1 className="text-title font-semibold">Thank you</h1>
          <p className="mt-2 text-pretty text-muted">Your payment is being confirmed. To see it here, open the link again.</p>
        </Note>
      );
    }
    const isGone = looking.state === "gone";
    return (
      <Note>
        <h1 className="text-title font-semibold">{isGone ? "This link does not work any more" : "This did not load"}</h1>
        <p className="mt-2 text-pretty text-muted">{isGone ? "Ask whoever sent it to you for a new one." : "Check your connection, then open the link again."}</p>
      </Note>
    );
  }
  const { paper, logo, services, confirming } = looking.shared;
  const { token } = looking.arrival;
  const isBusy = paying.state === "leaving" || paying.state === "confirming";
  const download = async () => {
    setProblem(null);
    await sharedInvoices.pdf(token).then(
      (file) => saveFile(file, `${paperFile(paper)}.pdf`),
      () => setProblem("The PDF did not load. Try again."),
    );
  };
  return (
    <main className="mx-auto w-full max-w-3xl px-4 py-6 sm:py-12 print:max-w-none print:p-0">
      <h1 className="sr-only">{paperTitle(paper)} from {paper.company}</h1>
      <div className="mb-4 flex flex-wrap items-center justify-end gap-2 print:hidden">
        <p role="status" className="flex-1 font-medium empty:hidden">{SAYS[paying.state === "no" && confirming ? "late" : paying.state]}</p>
        <p role="alert" className="flex-1 text-stop empty:hidden">{problem ?? paying.problem}</p>
        <Button variant="ghost" onClick={() => print()}>Print</Button>
        <Button onClick={() => void download()}>Download PDF</Button>
        {paper.due > 0 && paying.state !== "late" && services.map((service, index) => (
          <Button key={service} variant={index === 0 ? "primary" : "secondary"} disabled={isBusy} onClick={() => void paying.pay(token, service)}>
            Pay ${formatMoney(paper.due)} with {SERVICE_NAMES[service]}
          </Button>
        ))}
      </div>
      <InvoicePaper paper={paper} logo={logo} />
    </main>
  );
}

const SAYS: Record<Paying, string | null> = {
  no: null,
  leaving: "Opening the payment page",
  confirming: "Your payment is being confirmed",
  late: "Your payment is not confirmed yet. That can take a few minutes. You can close this page.",
  paid: "Paid. Thank you",
};

function Note({ children }: { readonly children: ReactNode }) {
  return <main className="mx-auto max-w-sm px-6 pt-[max(3rem,24vh)]">{children}</main>;
}
