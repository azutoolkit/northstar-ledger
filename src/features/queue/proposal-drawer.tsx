"use client";

import { AnimatePresence, motion } from "motion/react";
import Link from "next/link";
import { type FormEvent, useEffect, useMemo, useRef, useState } from "react";
import { today } from "@/data/clock";
import { useSession } from "@/data/session";
import { useLedger } from "@/data/use-ledger";
import { type Books, type Proposal, findById, personName, vendorName } from "@/ledger/books";
import { ZERO, formatMoney } from "@/ledger/money";
import { assess, billLines, findStops } from "@/ledger/policy";
import { type Action, useActions } from "@/features/command/actions";
import { Facts, Section } from "@/features/shared/facts";
import { dateTime, dueLabel, shortDate } from "@/features/shared/format";
import { JournalPreview } from "@/features/shared/journal-preview";
import { Money } from "@/features/shared/money";
import { Button } from "@/ui/button";
import { Field } from "@/ui/field";
import { SETTLE } from "@/ui/motion";
import { Drawer, DrawerLayout } from "@/ui/sheet";
import { EmptyState } from "@/ui/states";
import { EditForm } from "./edit-form";
import { Evidence } from "./evidence";
import { StopNotice } from "./stop-notice";
import { useDecisions } from "./use-decisions";
import { useDraft } from "./use-draft";

export type DrawerIntent = "read" | "edit" | "reject";

interface ProposalDrawerProps {
  readonly books: Books;
  readonly id: string | null;
  readonly intent: DrawerIntent;
  readonly onClose: () => void;
  readonly onClosed: () => void;
}

export function ProposalDrawer({ books, id, intent, onClose, onClosed }: ProposalDrawerProps) {
  const proposal = id ? findById(books.proposals, id) : undefined;
  return (
    <Drawer open={id !== null} onClose={onClose} onClosed={onClosed}>
      {!proposal ? (
        <DrawerLayout title="Not found">
          <EmptyState title="This proposal does not exist">The link may come from other sample data.</EmptyState>
        </DrawerLayout>
      ) : proposal.status === "PENDING" ? (
        // A new version is a new review: whatever was typed against the old one is dropped.
        <Review key={`${proposal.id}-${proposal.revision}`} books={books} proposal={proposal} intent={intent} onDone={onClose} />
      ) : (
        <Decided books={books} proposal={proposal} onDone={onClose} />
      )}
    </Drawer>
  );
}

const billSubtitle = (proposal: Proposal): string => `Bill ${proposal.billNumber}, dated ${shortDate(proposal.billDate)}`;

interface ReviewProps {
  readonly books: Books;
  readonly proposal: Proposal;
  readonly intent: DrawerIntent;
  readonly onDone: () => void;
}

function Review({ books, proposal, intent, onDone }: ReviewProps) {
  const { actor } = useSession();
  const { mayChange } = useLedger();
  const { approve, reject, undo, refuse } = useDecisions();
  const [mode, setMode] = useState<DrawerIntent>(intent);
  const [bankConfirmed, setBankConfirmed] = useState(false);
  const draft = useDraft(books, proposal);
  // The sheet stays up while it slides away; a second key press must not decide twice.
  const isDone = useRef(false);

  const vendor = vendorName(books, proposal.vendorId);
  const live: Proposal = { ...proposal, ...draft.terms };
  const assessment = assess(books, live);
  const duplicate = assessment.stops.find((stop) => stop.kind === "duplicate");
  const isBlocked = !draft.terms || findStops(books, bankConfirmed ? { ...live, bankVerifiedBy: actor.id } : live).length > 0;
  const approvals = draft.changed ? [] : proposal.approvals;
  const approvedByMe = proposal.approvals.some((approval) => approval.by === actor.id);
  const needsAnother = approvals.length + 1 < assessment.approvalsRequired;

  const finish = () => {
    isDone.current = true;
    onDone();
  };

  const onApprove = () => {
    if (isDone.current) return;
    if (!draft.terms) return refuse("Fix the highlighted fields first.");
    const result = approve(proposal, {
      ...(draft.changed ? { terms: draft.terms } : {}),
      ...(bankConfirmed ? { bankVerified: true } : {}),
    });
    if (result.ok) finish();
    else refuse(result.error.message);
  };

  const onReject = (reason: string) => {
    if (isDone.current) return;
    const result = reject(proposal, reason);
    if (result.ok) finish();
    else refuse(result.error.message);
  };

  const onWithdraw = () => {
    if (isDone.current) return;
    undo(proposal);
    finish();
  };

  const canDecide = mayChange && !approvedByMe;
  const isDuplicate = duplicate !== undefined;
  const latestApprove = useRef(onApprove);
  useEffect(() => {
    latestApprove.current = onApprove;
  });
  const actions = useMemo<readonly Action[]>(() => {
    if (!canDecide) return [];
    const rejecting: Action = { id: "reject", label: "Reject this bill", shortcut: "R", group: "Here", run: () => setMode("reject") };
    if (isDuplicate) return [rejecting];
    return [
      { id: "approve", label: "Approve this bill", shortcut: "A", group: "Here", run: () => latestApprove.current() },
      { id: "edit", label: "Edit this bill", shortcut: "E", group: "Here", run: () => setMode((now) => (now === "edit" ? "read" : "edit")) },
      rejecting,
    ];
  }, [canDecide, isDuplicate]);
  useActions(actions);

  const footer = approvedByMe ? (
    <div className="flex items-center justify-between gap-4">
      <p className="text-muted">You approved this. It needs one more person.</p>
      <Button onClick={onWithdraw}>Take back</Button>
    </div>
  ) : mode === "reject" ? (
    <RejectForm initial={duplicate ? `Duplicate of ${duplicate.bill.number}` : ""} onCancel={() => setMode("read")} onReject={onReject} />
  ) : (
    <>
      {assessment.approvalsRequired === 2 && (
        <p className="mb-3 text-muted">
          {approvals[0]
            ? `${personName(books, approvals[0].by)} approved ${shortDate(approvals[0].at)}. Your approval posts it.`
            : `Over ${formatMoney(books.policy.dualApprovalAbove)}, so two people must approve.`}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        {!duplicate && (
          <>
            <Button variant="primary" shortcut="A" disabled={isBlocked} onClick={onApprove} className="flex-1">
              {needsAnother ? "Give first approval" : draft.changed ? "Save and approve" : "Approve"}
            </Button>
            <Button shortcut="E" aria-expanded={mode === "edit"} onClick={() => setMode(mode === "edit" ? "read" : "edit")}>
              Edit
            </Button>
          </>
        )}
        <Button variant="danger" shortcut="R" onClick={() => setMode("reject")} className={duplicate ? "flex-1" : ""}>
          Reject
        </Button>
      </div>
    </>
  );

  return (
    <DrawerLayout title={vendor} subtitle={billSubtitle(proposal)} footer={mayChange ? footer : undefined}>
      <div className="mt-2 mb-6">
        <Money amount={live.amount} className="text-figure font-medium" />
        <p className="mt-1 text-muted">{dueLabel(live.dueDate)}</p>
      </div>

      {assessment.stops.map((stop) => (
        <StopNotice
          key={stop.kind}
          stop={stop}
          vendor={vendor}
          bankConfirmed={bankConfirmed}
          onConfirmBank={setBankConfirmed}
          onUseToday={() => draft.set("postingDate", today())}
        />
      ))}

      <p className="text-pretty">{proposal.rationale}</p>

      <AnimatePresence initial={false}>
        {mode === "edit" && !duplicate && canDecide && (
          <motion.div
            className="-mx-1 overflow-hidden px-1"
            initial={{ height: 0, opacity: 0 }}
            animate={{ height: "auto", opacity: 1 }}
            exit={{ height: 0, opacity: 0 }}
            transition={SETTLE}
          >
            <div className="pt-5">
              <EditForm draft={draft} />
            </div>
          </motion.div>
        )}
      </AnimatePresence>

      {!duplicate && (
        <Section title="What this will post" aside={<span className="text-muted">{shortDate(live.postingDate)}</span>}>
          <JournalPreview caption="Journal entry this approval will post" lines={billLines({ account: live.account, amount: draft.terms?.amount ?? ZERO })} />
        </Section>
      )}
      <Evidence proposal={live} assessment={assessment} />
    </DrawerLayout>
  );
}

interface RejectFormProps {
  readonly initial: string;
  readonly onCancel: () => void;
  readonly onReject: (reason: string) => void;
}

function RejectForm({ initial, onCancel, onReject }: RejectFormProps) {
  const [reason, setReason] = useState(initial);
  const submit = (event: FormEvent) => {
    event.preventDefault();
    onReject(reason);
  };
  return (
    <form onSubmit={submit}>
      <Field label="Why reject it?">
        {(control) => (
          <input {...control} autoFocus autoComplete="off" maxLength={200} placeholder="We did not order this" value={reason} onChange={(event) => setReason(event.target.value)} />
        )}
      </Field>
      <div className="mt-3 flex justify-end gap-2">
        <Button variant="ghost" onClick={onCancel}>
          Keep it
        </Button>
        <Button type="submit" variant="danger" disabled={!reason.trim()}>
          Reject bill
        </Button>
      </div>
    </form>
  );
}

function Decided({ books, proposal, onDone }: Omit<ReviewProps, "intent">) {
  const { undo } = useDecisions();
  const bill = proposal.billId ? findById(books.bills, proposal.billId) : undefined;
  const entry = bill && findById(books.journal, bill.entryId);
  const isAutomatic = proposal.status === "AUTO_APPLIED";
  const people = proposal.approvals.map((approval) => personName(books, approval.by)).join(" and ");

  return (
    <DrawerLayout
      title={vendorName(books, proposal.vendorId)}
      subtitle={billSubtitle(proposal)}
      footer={
        <div className="flex items-center justify-between gap-4">
          <p className="text-pretty text-muted">{entry ? "Undoing posts a reversing entry." : "Nothing was posted."}</p>
          <Button
            onClick={() => {
              undo(proposal);
              onDone();
            }}
          >
            {entry ? "Undo posting" : "Put back in queue"}
          </Button>
        </div>
      }
    >
      <div className="mt-2 mb-6">
        <Money amount={proposal.amount} className="text-figure font-medium" />
      </div>
      <Facts
        items={[
          ["Decision", isAutomatic ? "Posted automatically" : proposal.status === "REJECTED" ? "Rejected" : `Approved by ${people}`],
          ...(proposal.rejection
            ? ([["By", personName(books, proposal.rejection.by)], ["Reason", proposal.rejection.reason]] as const)
            : []),
          ["When", dateTime(proposal.decidedAt ?? proposal.receivedAt)],
          ...(entry
            ? ([["Entry", <Link key="entry" href={`/ledger?entry=${entry.id}`} className="figures underline decoration-line-strong underline-offset-4 hover:decoration-current">{entry.number}</Link>]] as const)
            : []),
        ]}
      />
      {entry && (
        <Section title="What was posted">
          <JournalPreview caption={`Journal entry ${entry.number}`} lines={entry.lines} />
        </Section>
      )}
      <Evidence proposal={proposal} assessment={assess(books, proposal)} />
    </DrawerLayout>
  );
}
