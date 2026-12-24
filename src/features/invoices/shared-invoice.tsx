"use client";

import { type ReactNode, useEffect, useRef, useState } from "react";
import { AccountRefused, type SharedInvoice, sharedInvoices } from "@/data/accounts";
import { Button } from "@/ui/button";
import { saveFile } from "@/ui/save-file";
import { InvoicePaper } from "./paper";

type Looking = { readonly state: "looking" | "gone" | "unreachable" } | { readonly state: "good"; readonly shared: SharedInvoice };

/** What somebody with an invoice's link sees. The token is in the part of the address that browsers never send. */
export function SharedInvoicePage() {
  const token = useRef("");
  const [looking, setLooking] = useState<Looking>({ state: "looking" });
  const [problem, setProblem] = useState<string | null>(null);

  useEffect(() => {
    token.current = location.hash.slice(1);
    const seen = token.current ? sharedInvoices.look(token.current) : Promise.reject(new AccountRefused("link_gone", ""));
    seen.then(
      (shared) => {
        document.title = `Invoice ${shared.paper.number} from ${shared.paper.company}`;
        setLooking({ state: "good", shared });
      },
      (error: unknown) => setLooking({ state: error instanceof AccountRefused && error.code !== "too_many_attempts" ? "gone" : "unreachable" }),
    );
    // Another link opened in the same tab changes only the part after `#`, which loads nothing by itself.
    const reload = () => location.reload();
    addEventListener("hashchange", reload);
    return () => removeEventListener("hashchange", reload);
  }, []);

  if (looking.state === "looking") return <Note><p role="status" className="text-muted">Opening the invoice</p></Note>;
  if (looking.state !== "good") {
    const isGone = looking.state === "gone";
    return (
      <Note>
        <h1 className="text-title font-semibold">{isGone ? "This link does not work any more" : "This did not load"}</h1>
        <p className="mt-2 text-pretty text-muted">{isGone ? "Ask whoever sent you the invoice for a new one." : "Check your connection, then open the link again."}</p>
      </Note>
    );
  }
  const { paper, logo } = looking.shared;
  const download = async () => {
    setProblem(null);
    await sharedInvoices.pdf(token.current).then(
      (file) => saveFile(file, `invoice-${paper.number}.pdf`),
      () => setProblem("The PDF did not load. Try again."),
    );
  };
  return (
    <main className="mx-auto w-full max-w-3xl px-4 py-6 sm:py-12 print:max-w-none print:p-0">
      <h1 className="sr-only">Invoice {paper.number} from {paper.company}</h1>
      <div className="mb-4 flex flex-wrap items-center justify-end gap-2 print:hidden">
        <p role="alert" className="flex-1 text-stop empty:hidden">{problem}</p>
        <Button variant="ghost" onClick={() => print()}>Print</Button>
        <Button onClick={() => void download()}>Download PDF</Button>
      </div>
      <InvoicePaper paper={paper} logo={logo} />
    </main>
  );
}

function Note({ children }: { readonly children: ReactNode }) {
  return <main className="mx-auto max-w-sm px-6 pt-[max(3rem,24vh)]">{children}</main>;
}
