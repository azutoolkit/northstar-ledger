"use client";

import Link from "next/link";
import { type ReactNode, useEffect } from "react";
import { ON_SERVER, useSession } from "@/data/session";
import type { Books } from "@/ledger/books";
import { Group } from "@/features/shared/group";
import { linkStyle } from "@/features/shared/link-style";
import { Page } from "@/features/shared/page";
import { Tabs } from "@/ui/tabs";
import { Account } from "./account";
import { BankFileSettings } from "./bank-file";
import { Company } from "./company";
import { Connections } from "./connections";
import { InvoiceLook } from "./invoice-look";
import { People } from "./people";
import { Automation, Limits } from "./policy-settings";

const TABS = [
  { href: "/settings", label: "General" },
  { href: "/settings/invoices", label: "Invoices" },
  { href: "/settings/connections", label: "Connections" },
  { href: "/settings/people", label: "People" },
  { href: "/settings/account", label: "Your account" },
] as const;

interface SettingsProps {
  readonly tab: (typeof TABS)[number]["href"];
  readonly children: (books: Books) => ReactNode;
}

function Settings({ tab, children }: SettingsProps) {
  return (
    <Page title="Settings">
      {(books) => (
        <>
          <Tabs label="Settings" current={tab} tabs={TABS} />
          <div className="space-y-12">{children(books)}</div>
        </>
      )}
    </Page>
  );
}

function useStanding() {
  const { actor, company, sample } = useSession();
  return { company, isOwner: actor.access === "OWNER", isReal: ON_SERVER && !sample };
}

/** Settings were one page once, and mails that were sent then lead to a part of it. */
const PARTS_THAT_MOVED = ["#connections", "#bank", "#accounting"];

export function GeneralSettings() {
  const { company, isOwner, isReal } = useStanding();
  // The server never sees this part of an address, so it cannot send anybody on.
  useEffect(() => {
    if (PARTS_THAT_MOVED.includes(location.hash)) location.replace(`/settings/connections${location.hash}`);
  }, []);
  return (
    <Settings tab="/settings">
      {({ policy }) => (
        <>
          {isReal && <Company key={company} isOwner={isOwner} />}
          <Automation policy={policy} isOwner={isOwner} />
          {/* Typed limits start over when somebody else changes them. */}
          <Limits key={[policy.autoLimit, policy.minConfidence, policy.dualApprovalAbove, policy.salesTaxBps, isOwner].join()} policy={policy} isOwner={isOwner} />
          {isReal && isOwner && (
            <Group title="Opening balances">
              <p className="px-3 text-pretty text-muted">
                What the company had and owed when these books began. <Link href="/opening" className={`text-ink ${linkStyle}`}>See opening balances</Link>
              </p>
            </Group>
          )}
        </>
      )}
    </Settings>
  );
}

export function InvoiceSettings() {
  const { isOwner } = useStanding();
  return (
    <Settings tab="/settings/invoices">
      {({ policy, letterhead }) => (
        <InvoiceLook key={[letterhead.color, letterhead.address, letterhead.instructions].join()} letterhead={letterhead} salesTaxBps={policy.salesTaxBps} isOwner={isOwner} />
      )}
    </Settings>
  );
}

export function ConnectionSettings() {
  const { isOwner, isReal } = useStanding();
  return (
    <Settings tab="/settings/connections">
      {() => (
        <>
          {isReal ? (
            <Connections isOwner={isOwner} />
          ) : (
            <Group title="Connections">
              <p className="px-3 text-pretty text-muted">{ON_SERVER ? "A sample company has nothing to connect. A real one" : "Connections need the server. With it, a company"} connects Square or PayPal here, so customers pay invoices online, its bank, so transactions come in by themselves, and its accounting software, so entries go there. <Link href="/export" className={`text-ink ${linkStyle}`}>Download the journal as a file</Link></p>
            </Group>
          )}
          {isOwner && (isReal ? (
            <BankFileSettings />
          ) : (
            <Group title="Paying vendors">
              <p className="px-3 text-pretty text-muted">A sample company writes made-up bank files. In a real one you enter here what your bank wants in them.</p>
            </Group>
          ))}
        </>
      )}
    </Settings>
  );
}

export function PeopleSettings() {
  const { isOwner, isReal } = useStanding();
  return (
    <Settings tab="/settings/people">
      {() =>
        isReal ? (
          <People isOwner={isOwner} />
        ) : (
          <Group title="People">
            <p className="px-3 text-pretty text-muted">Nobody signs in to a sample company. In a real one you invite people here and choose what each may do.</p>
          </Group>
        )
      }
    </Settings>
  );
}

export function AccountSettings() {
  const { isReal } = useStanding();
  return (
    <Settings tab="/settings/account">
      {() =>
        isReal ? (
          <Account />
        ) : (
          <Group title="Your account">
            <p className="px-3 text-pretty text-muted">Nobody signs in to a sample company. In a real one you change your name and password here, and protect your account with codes from an app.</p>
          </Group>
        )
      }
    </Settings>
  );
}
