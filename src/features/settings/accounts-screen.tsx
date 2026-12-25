"use client";

import Link from "next/link";
import { useState } from "react";
import { useSession } from "@/data/session";
import { useLedger } from "@/data/use-ledger";
import { type Account, type AccountCategory, categoryOf, isNeeded, isOwnAccount } from "@/ledger/accounts";
import { Group } from "@/features/shared/group";
import { linkStyle } from "@/features/shared/link-style";
import { Page } from "@/features/shared/page";
import { Button } from "@/ui/button";
import { Modal } from "@/ui/sheet";
import { useToasts } from "@/ui/toast";
import { AccountName } from "./account-name";
import { NewAccount } from "./new-account";

const KINDS: readonly (readonly [AccountCategory, string])[] = [["Asset", "Assets"], ["Liability", "Liabilities"], ["Equity", "Equity"], ["Revenue", "Revenue"], ["Expense", "Expenses"]];

/** The company's list of accounts. Everybody may look, and only an owner changes it. */
export function AccountsScreen() {
  const isOwner = useSession().actor.access === "OWNER";
  const [isAdding, setIsAdding] = useState(false);
  return (
    <Page title="Accounts" aside={isOwner && <Button variant="primary" onClick={() => setIsAdding(true)}>Add account</Button>}>
      {({ accounts }) => (
        <>
          <p className="mb-8 px-3 text-pretty text-muted">
            {isOwner ? "Rename any account, retire what you do not use, and add your own." : "Only an owner can change these."} Statements, files and connected accounting software use these names. <Link href="/settings" className={`text-ink ${linkStyle}`}>Back to settings</Link>
          </p>
          <div className="space-y-10">
            {KINDS.map(([kind, title]) => (
              <Group key={kind} title={title}>
                <ul>
                  {accounts.filter(({ code }) => categoryOf(code) === kind).map((account) => <Row key={account.code} account={account} isOwner={isOwner} />)}
                </ul>
              </Group>
            ))}
          </div>
          <Modal title="Add account" open={isAdding} onClose={() => setIsAdding(false)}>
            <NewAccount onDone={() => setIsAdding(false)} />
          </Modal>
        </>
      )}
    </Page>
  );
}

function detailsOf({ code, purpose, retired }: Account): string {
  const told = [
    retired && "Retired, cannot be chosen",
    isOwnAccount(code) && "Added by your company",
    purpose === "LASTING" && "Kept for years",
    purpose === "LOAN" && "Loan",
    isNeeded(code) && "Northstar posts here by itself",
  ];
  return told.filter(Boolean).join(" · ");
}

function Row({ account, isOwner }: { readonly account: Account; readonly isOwner: boolean }) {
  const { run, preview } = useLedger();
  const { show } = useToasts();
  const [isOpen, setIsOpen] = useState(false);
  const { code, name, retired } = account;
  const told = detailsOf(account);

  const setRetired = (next: boolean) => {
    const result = run({ type: "change_account", code, retired: next });
    show({ text: result.ok ? `${name} is ${next ? "retired" : "back in use"}` : result.error.message });
  };
  const remove = () => {
    const result = run({ type: "remove_account", code });
    show({ text: result.ok ? `${name} is removed` : result.error.message });
  };
  return (
    <li className="border-b px-3 py-3 last:border-b-0">
      <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
        <span className="figures w-14 text-muted">{code}</span>
        <div className="min-w-40 flex-1">
          <h3 className={`wrap-anywhere font-medium ${retired ? "text-muted" : ""}`}>{name}</h3>
          {told && <p className="text-pretty text-muted">{told}</p>}
        </div>
        {isOwner && !isOpen && (
          <div className="flex gap-1">
            <Button variant="ghost" aria-label={`Rename ${name}`} onClick={() => setIsOpen(true)}>Rename</Button>
            {!isNeeded(code) && <Button variant="ghost" aria-label={`${retired ? "Bring back" : "Retire"} ${name}`} onClick={() => setRetired(!retired)}>{retired ? "Bring back" : "Retire"}</Button>}
            {/* Offered only while nothing names it, as far as this page knows. The server looks at all of the books. */}
            {preview({ type: "remove_account", code }).ok && <Button variant="ghost" aria-label={`Remove ${name}`} onClick={remove}>Remove</Button>}
          </div>
        )}
      </div>
      {isOpen && <AccountName account={account} onDone={() => setIsOpen(false)} />}
    </li>
  );
}
