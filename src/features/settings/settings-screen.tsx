"use client";

import Link from "next/link";
import { ON_SERVER, useSession } from "@/data/session";
import { linkStyle } from "@/features/shared/link-style";
import { Page } from "@/features/shared/page";
import { Automation, Limits } from "./policy-settings";
import { People } from "./people";
import { Security } from "./security";
import { Group } from "./group";

export function SettingsScreen() {
  const { actor, sample } = useSession();
  const isOwner = actor.access === "OWNER";
  return (
    <Page title="Settings">
      {({ policy }) => (
        <div className="space-y-12">
          <Automation policy={policy} isOwner={isOwner} />
          {/* Typed limits start over when somebody else changes them. */}
          <Limits key={[policy.autoLimit, policy.minConfidence, policy.dualApprovalAbove, policy.salesTaxBps, isOwner].join()} policy={policy} isOwner={isOwner} />
          {ON_SERVER && !sample ? (
            <>
              <People isOwner={isOwner} />
              <Security />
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
              <p className="px-3 text-pretty text-muted">A sample company has no accounts. In a real one you invite people here, choose what each may do, and protect your own account.</p>
            </Group>
          )}
        </div>
      )}
    </Page>
  );
}
