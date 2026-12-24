"use client";

import { ChevronRight } from "lucide-react";
import { AnimatePresence, motion } from "motion/react";
import Link from "next/link";
import { type ReactNode, useCallback, useMemo, useState } from "react";
import { useSession } from "@/data/session";
import { useLedger } from "@/data/use-ledger";
import { type Books, vendorName } from "@/ledger/books";
import { type Action, useActions } from "@/features/command/actions";
import { CollapsingRow } from "@/features/shared/collapsing-row";
import { Page } from "@/features/shared/page";
import { useOpenItem } from "@/features/shared/use-open-item";
import { useRowFocus } from "@/features/shared/use-row-focus";
import { cx } from "@/ui/cx";
import { SETTLE } from "@/ui/motion";
import { EmptyState } from "@/ui/states";
import { type QueueItem, groupQueue, needsALook } from "./groups";
import { AddBill, IncomingBills } from "./incoming-bills";
import { type DrawerIntent, ProposalDrawer } from "./proposal-drawer";
import { QueueRow } from "./queue-row";
import { useDecisions } from "./use-decisions";
import { useIncomingBills } from "./use-incoming-bills";

const BUTTON_LINK = "inline-flex h-9 items-center rounded-lg border border-line-strong bg-surface px-3 font-medium transition hover:bg-selected";

export function QueueScreen() {
  const incoming = useIncomingBills();
  return (
    <Page title="Queue" aside={incoming && <AddBill onAdd={incoming.add} />}>
      {(books) => (
        <>
          {incoming && <IncomingBills sending={incoming.sending} documents={books.documents} onDecide={(document, what) => void incoming.decide(document, what)} />}
          <Queue books={books} isExpecting={(incoming?.sending.length ?? 0) + books.documents.length > 0} />
        </>
      )}
    </Page>
  );
}

function Queue({ books, isExpecting }: { readonly books: Books; readonly isExpecting: boolean }) {
  const { actor, client } = useSession();
  const mayBringBalances = actor.access === "OWNER" && client.work !== undefined;
  const { mayChange } = useLedger();
  const { approve, refuse } = useDecisions();
  const { id: openId, open, close } = useOpenItem("proposal");
  const [intent, setIntent] = useState<DrawerIntent>("read");
  const [showAutomatic, setShowAutomatic] = useState(false);

  const groups = useMemo(() => groupQueue(books, actor.id), [books, actor.id]);
  const { stopped, yours, waiting, automatic } = groups;
  const items = useMemo(() => [...stopped, ...yours, ...waiting], [stopped, yours, waiting]);
  const ids = useMemo(() => items.map((item) => item.proposal.id), [items]);

  const openAs = useCallback(
    (id: string, next: DrawerIntent) => {
      setIntent(next);
      open(id);
    },
    [open],
  );
  const openNext = useCallback((id: string) => openAs(id, "read"), [openAs]);
  const { register, remember, restore, focused, actions: moves } = useRowFocus(ids, openId ? openNext : undefined);

  const actions = useMemo<readonly Action[]>(() => {
    const here = (): QueueItem | undefined => {
      const id = focused();
      const item = items.find((candidate) => candidate.proposal.id === id);
      if (!item) refuse("Choose a bill first. J and K move through the list.");
      return item;
    };
    const withRow = (next: DrawerIntent) => () => {
      const item = here();
      if (!item) return;
      openAs(item.proposal.id, next);
    };
    if (items.length === 0) return [];
    // An open drawer offers its own decisions, about the bill it shows.
    if (openId || !mayChange) return moves;
    const isReady = () => focused() !== undefined;
    return [
      ...moves,
      {
        id: "approve", label: "Approve", shortcut: "A", group: "Here", isReady,
        run: () => {
          const item = here();
          if (!item) return;
          // Anything that needs a judgement is opened, not approved from a distance.
          if (needsALook(item)) return openAs(item.proposal.id, "read");
          const result = approve(item.proposal);
          if (!result.ok) return refuse(result.error.message);
          requestAnimationFrame(() => requestAnimationFrame(restore));
        },
      },
      { id: "edit", label: "Edit", shortcut: "E", group: "Here", isReady, run: withRow("edit") },
      { id: "reject", label: "Reject", shortcut: "R", group: "Here", isReady, run: withRow("reject") },
    ];
  }, [items, openId, mayChange, moves, focused, openAs, approve, refuse, restore]);
  useActions(actions);

  const row = ({ proposal, assessment, secondPerson }: QueueItem) => (
    <CollapsingRow key={proposal.id}>
      <QueueRow
        ref={register(proposal.id)}
        vendor={vendorName(books, proposal.vendorId)}
        proposal={proposal}
        amount={proposal.amount}
        stop={assessment.stops[0]}
        approvals={secondPerson || proposal.approvals.length > 0 ? proposal.approvals.length : undefined}
        isOpen={openId === proposal.id}
        onOpen={() => openAs(proposal.id, "read")}
        onFocus={() => remember(proposal.id)}
      />
    </CollapsingRow>
  );

  return (
    <>
      {stopped.length + yours.length === 0 && !isExpecting && (books.lastEntry === 0 && mayBringBalances ? (
        <EmptyState title="Your books are empty" action={<Link href="/opening" className={BUTTON_LINK}>Bring opening balances</Link>}>
          Start with what the company has and owes. Or add a bill, and it appears here.
        </EmptyState>
      ) : (
        <EmptyState
          title="All caught up"
          action={
            <Link href="/ledger" className={BUTTON_LINK}>
              See what was posted
            </Link>
          }
        >
          Nothing needs a decision. New bills appear here when the agent is not sure enough to post them.
        </EmptyState>
      ))}
      <Group title="Stopped" items={stopped} row={row} />
      <Group title="Needs your decision" items={yours} row={row} />
      <Group title="Waiting for someone else" items={waiting} row={row} />

      {automatic.length > 0 && (
        <section className="mt-10">
          <button
            type="button"
            aria-expanded={showAutomatic}
            onClick={() => setShowAutomatic(!showAutomatic)}
            className="flex h-9 items-center gap-1.5 rounded-lg px-3 text-muted transition hover:bg-hover hover:text-ink"
          >
            <ChevronRight aria-hidden className={cx("size-4 transition duration-200", showAutomatic && "rotate-90")} />
            Handled automatically today
            <span className="figures">{automatic.length}</span>
          </button>
          <AnimatePresence initial={false}>
            {showAutomatic && (
              <motion.ul className="overflow-hidden" initial={{ height: 0, opacity: 0 }} animate={{ height: "auto", opacity: 1 }} exit={{ height: 0, opacity: 0 }} transition={SETTLE}>
                {automatic.map((proposal) => (
                  <li key={proposal.id} className="border-b last:border-b-0">
                    <QueueRow
                      ref={register(proposal.id)}
                      vendor={vendorName(books, proposal.vendorId)}
                      proposal={proposal}
                      amount={proposal.amount}
                      isOpen={openId === proposal.id}
                      onOpen={() => openAs(proposal.id, "read")}
                      onFocus={() => undefined}
                    />
                  </li>
                ))}
              </motion.ul>
            )}
          </AnimatePresence>
        </section>
      )}
      <ProposalDrawer books={books} id={openId} intent={intent} onClose={close} onClosed={restore} />
    </>
  );
}

interface GroupProps {
  readonly title: string;
  readonly items: readonly QueueItem[];
  readonly row: (item: QueueItem) => ReactNode;
}

function Group({ title, items, row }: GroupProps) {
  return (
    <AnimatePresence initial={false}>
      {items.length > 0 && (
        <motion.section className="overflow-hidden not-first:mt-9" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0, height: 0 }} transition={SETTLE}>
          <h2 className="mb-1.5 flex gap-2 px-3 font-medium">
            {title}
            <span className="figures text-muted">{items.length}</span>
          </h2>
          <ul>
            <AnimatePresence initial={false}>{items.map(row)}</AnimatePresence>
          </ul>
        </motion.section>
      )}
    </AnimatePresence>
  );
}
