"use client";

import Link from "next/link";
import { useState } from "react";
import { useOpening } from "@/data/use-opening";
import { longDate } from "@/features/shared/format";
import { JournalPreview } from "@/features/shared/journal-preview";
import { linkStyle } from "@/features/shared/link-style";
import { Page } from "@/features/shared/page";
import type { JournalEntry } from "@/ledger/journal";
import { Button } from "@/ui/button";
import { EmptyState, SkeletonRows } from "@/ui/states";
import { OpeningForm } from "./opening-form";
import { useOpeningCommands } from "./use-opening-commands";

export function OpeningScreen() {
  const opening = useOpening();
  return (
    <Page title="Opening balances">
      {() =>
        !opening ? (
          <EmptyState title="Nothing to see here">Opening balances are brought along by an owner, and need the server.</EmptyState>
        ) : opening.unreachable ? (
          <EmptyState title="The ledger could not be reached" action={<Button onClick={opening.reload}>Try again</Button>}>Nothing was lost.</EmptyState>
        ) : !opening.state ? (
          <SkeletonRows label="Loading opening balances" />
        ) : opening.state.entry ? (
          <Posted entry={opening.state.entry} kept={opening.state.kept ?? undefined} />
        ) : (
          <OpeningForm state={opening.state} />
        )
      }
    </Page>
  );
}

function Posted({ entry, kept }: { readonly entry: JournalEntry; readonly kept: string | undefined }) {
  const { busy, takeBack } = useOpeningCommands();
  const [isSure, setIsSure] = useState(false);
  return (
    <div className="max-w-2xl px-3">
      <p className="mb-7 text-pretty text-muted">
        These books begin on {longDate(entry.postingDate)}. The old invoices and bills are under{" "}
        <Link href="/invoices" className={linkStyle}>Invoices</Link> and <Link href="/bills" className={linkStyle}>Bills</Link>, and take payments like any other.
      </p>
      <JournalPreview caption="The opening entry" lines={entry.lines} />
      <div className="mt-8 border-t pt-5">
        {kept ? (
          <p className="text-pretty text-muted">They can no longer be taken back. {kept}</p>
        ) : isSure ? (
          <div className="flex flex-wrap items-center justify-between gap-3">
            <p className="min-w-60 flex-1 text-pretty text-muted">The entry is reversed, and its invoices and bills are voided. Then you can start again.</p>
            <div className="flex gap-2">
              <Button variant="ghost" onClick={() => setIsSure(false)}>Keep them</Button>
              <Button variant="danger" autoFocus disabled={busy} onClick={() => void takeBack()}>Take back</Button>
            </div>
          </div>
        ) : (
          <div className="flex flex-wrap items-center justify-between gap-3">
            <p className="min-w-60 flex-1 text-pretty text-muted">Something wrong? Take them back until the month is locked or one of the documents is paid.</p>
            <Button onClick={() => setIsSure(true)}>Take back opening balances</Button>
          </div>
        )}
      </div>
    </div>
  );
}
