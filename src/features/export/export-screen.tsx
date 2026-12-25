"use client";

import Link from "next/link";
import { useEffect, useRef } from "react";
import { CALLED } from "@/data/connections";
import type { ExportState } from "@/data/exports";
import { ON_SERVER, useSession } from "@/data/session";
import { useExport } from "@/data/use-export";
import { Trouble } from "@/features/account/parts";
import { useAsking } from "@/features/account/use-asking";
import { BUTTON_LINK, linkStyle } from "@/features/shared/link-style";
import { Page } from "@/features/shared/page";
import { Button } from "@/ui/button";
import { EmptyState, SkeletonRows } from "@/ui/states";
import { JournalFile } from "./journal-file";
import { Setup } from "./setup";
import { Standing } from "./standing";

export function ExportScreen() {
  const { sample } = useSession();
  return (
    <Page title="Accounting export">
      {({ periods }) => (
        <div className="space-y-14">
          {ON_SERVER && !sample ? (
            <Sending />
          ) : (
            <p className="max-w-2xl px-3 text-pretty text-muted">
              A real company connects QuickBooks, Xero or NetSuite, and its entries go there within minutes. This is a sample, so there is only the file.
            </p>
          )}
          <JournalFile firstDay={periods[0]?.start} />
        </div>
      )}
    </Page>
  );
}

export type Exporting = Pick<ReturnType<typeof useExport>, "exports" | "changed">;

function Sending() {
  const { actor } = useSession();
  const { state, unreachable, reload, ...exporting } = useExport();
  const isOwner = actor.access === "OWNER";
  if (unreachable) return <EmptyState title="The export could not be loaded" action={<Button onClick={reload}>Try again</Button>}>Check your connection, then try again.</EmptyState>;
  if (!state) return <SkeletonRows label="Loading the export" />;
  if (!state.service) {
    return (
      <div className="px-3">
        <p className="max-w-2xl text-pretty text-muted">
          Connect QuickBooks, Xero or NetSuite, and every entry goes there within minutes of being posted. Nothing comes back from there into these books.
        </p>
        {isOwner ? <Link href="/settings/connections#accounting" className={`mt-5 ${BUTTON_LINK}`}>Connect accounting software</Link> : <p className="mt-3 text-muted">An owner can do that under Settings.</p>}
      </div>
    );
  }
  if (state.firstDay) return <Standing state={state} firstDay={state.firstDay} isOwner={isOwner} {...exporting} />;
  return <Beginning state={state} isOwner={isOwner} {...exporting} />;
}

function Beginning({ state, isOwner, ...exporting }: Exporting & { readonly state: ExportState; readonly isOwner: boolean }) {
  const { service, company, live, trouble, readAt } = state;
  const name = service ? CALLED[service] : "";
  if (!live) {
    return (
      <p className="max-w-2xl px-3 text-pretty text-muted">
        {trouble ?? `Choose first which company in ${name} these books are for.`} <Link href="/settings/connections#accounting" className={`text-ink ${linkStyle}`}>Go to settings</Link>
      </p>
    );
  }
  if (!isOwner) return <p className="max-w-2xl px-3 text-pretty text-muted">{name} is connected to {company}. An owner still has to choose the accounts and start the export.</p>;
  return readAt ? <Setup state={state} {...exporting} /> : <FirstLook name={name} {...exporting} />;
}

/** Which accounts there are is asked once by itself. */
function FirstLook({ name, exports, changed }: Exporting & { readonly name: string }) {
  const { busy, problem, ask } = useAsking();
  const hasAsked = useRef(false);
  const look = () =>
    void ask(async () => {
      await exports.readAccounts();
      await changed();
    });
  useEffect(() => {
    if (hasAsked.current) return;
    hasAsked.current = true;
    look();
  });
  if (!problem) return <SkeletonRows label={`Looking at the accounts in ${name}`} />;
  return (
    <div className="px-3">
      <Trouble problem={problem} />
      <Button className="mt-3" disabled={busy} onClick={look}>Try again</Button>
    </div>
  );
}
