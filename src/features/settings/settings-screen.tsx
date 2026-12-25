"use client";

import Link from "next/link";
import { ON_SERVER, useSession } from "@/data/session";
import { linkStyle } from "@/features/shared/link-style";
import { Page } from "@/features/shared/page";
import { Automation, Limits } from "./policy-settings";
import { Account } from "./account";
import { BankFileSettings } from "./bank-file";
import { Connections } from "./connections";
import { Company } from "./company";
import { Customers } from "./customers";
import { InvoiceLook } from "./invoice-look";
import { People } from "./people";
import { Group } from "@/features/shared/group";

export function SettingsScreen() {
  const { actor, company, sample } = useSession();
  const isOwner = actor.access === "OWNER";
  return (
    <Page title="Settings">
      {({ policy, customers, letterhead }) => (
        <div className="space-y-12">
          {ON_SERVER && !sample && <Company key={company} isOwner={isOwner} />}
          <Automation policy={policy} isOwner={isOwner} />
          {/* Typed limits start over when somebody else changes them. */}
          <Limits key={[policy.autoLimit, policy.minConfidence, policy.dualApprovalAbove, policy.salesTaxBps, isOwner].join()} policy={policy} isOwner={isOwner} />
          <InvoiceLook key={[letterhead.color, letterhead.address, letterhead.instructions].join()} letterhead={letterhead} salesTaxBps={policy.salesTaxBps} isOwner={isOwner} />
          {ON_SERVER && !sample ? (
            <Connections isOwner={isOwner} />
          ) : (
            <Group title="Connections">
              <p className="px-3 text-pretty text-muted">{ON_SERVER ? "A sample company has nothing to connect. A real one" : "Connections need the server. With it, a company"} connects Square or PayPal here, so customers pay invoices online, its bank, so transactions come in by themselves, and its accounting software, so entries go there. <Link href="/export" className={`text-ink ${linkStyle}`}>Download the journal as a file</Link></p>
            </Group>
          )}
          {isOwner && (ON_SERVER && !sample ? (
            <BankFileSettings />
          ) : (
            <Group title="Paying vendors">
              <p className="px-3 text-pretty text-muted">A sample company writes made-up bank files. In a real one you enter here what your bank wants in them.</p>
            </Group>
          ))}
          <Group title="Accounts">
            <p className="px-3 text-pretty text-muted">
              What money is booked to, such as Rent or Sales Revenue. {isOwner ? "Rename them and add your own." : "Only an owner can change them."} <Link href="/settings/accounts" className={`text-ink ${linkStyle}`}>See accounts</Link>
            </p>
          </Group>
          <Customers customers={customers} />
          {ON_SERVER && !sample ? (
            <>
              <People isOwner={isOwner} />
              <Account />
              {isOwner && (
                <Group title="Opening balances">
                  <p className="px-3 text-pretty text-muted">
                    What the company had and owed when these books began. <Link href="/opening" className={`text-ink ${linkStyle}`}>See opening balances</Link>
                  </p>
                </Group>
              )}
            </>
          ) : (
            <Group title="People and security">
              <p className="px-3 text-pretty text-muted">A sample company has no accounts. In a real one you invite people here, choose what each may do, name the company, and protect your own account.</p>
            </Group>
          )}
        </div>
      )}
    </Page>
  );
}
