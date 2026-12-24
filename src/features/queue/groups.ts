import type { Books, Proposal } from "@/ledger/books";
import { type Assessment, assess } from "@/ledger/policy";
import { isToday } from "@/features/shared/format";

export interface QueueItem {
  readonly proposal: Proposal;
  readonly assessment: Assessment;
  readonly approvedByMe: boolean;
}

export interface QueueGroups {
  readonly stopped: readonly QueueItem[];
  readonly yours: readonly QueueItem[];
  readonly waiting: readonly QueueItem[];
  readonly automatic: readonly Proposal[];
}

const oldestFirst = (a: Proposal, b: Proposal): number => a.receivedAt.localeCompare(b.receivedAt);

export function groupQueue(books: Books, actorId: string): QueueGroups {
  const items: readonly QueueItem[] = books.proposals
    .filter((proposal) => proposal.status === "PENDING")
    .toSorted(oldestFirst)
    .map((proposal) => ({
      proposal,
      assessment: assess(books, proposal),
      approvedByMe: proposal.approvals.some((approval) => approval.by === actorId),
    }));
  return {
    stopped: items.filter((item) => item.assessment.tier === 3),
    yours: items.filter((item) => item.assessment.tier !== 3 && !item.approvedByMe),
    waiting: items.filter((item) => item.assessment.tier !== 3 && item.approvedByMe),
    automatic: books.proposals.filter((p) => p.status === "AUTO_APPLIED" && isToday(p.decidedAt ?? p.receivedAt)).toSorted(oldestFirst),
  };
}

export const decisionsWaiting = (books: Books, actorId: string): number => {
  const { stopped, yours } = groupQueue(books, actorId);
  return stopped.length + yours.length;
};
