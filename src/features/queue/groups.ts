import type { Books, Proposal } from "@/ledger/books";
import { type Assessment, type SecondPerson, assess, whySecondPerson } from "@/ledger/policy";
import { isToday } from "@/features/shared/format";

export interface QueueItem {
  readonly proposal: Proposal;
  readonly assessment: Assessment;
  readonly approvedByMe: boolean;
  readonly secondPerson: SecondPerson | null;
}

export interface QueueGroups {
  readonly stopped: readonly QueueItem[];
  readonly yours: readonly QueueItem[];
  readonly waiting: readonly QueueItem[];
  readonly automatic: readonly Proposal[];
}

/** Why this person's own approval is not enough, if it is not. */
export function whyNotAlone(books: Books, proposal: Proposal, actorId: string): SecondPerson | null {
  const approvals = proposal.approvals.some(({ by }) => by === actorId) ? proposal.approvals : [...proposal.approvals, { by: actorId, at: proposal.receivedAt }];
  return whySecondPerson(books, { ...proposal, approvals });
}

/** Whether somebody should read this bill before they approve it, and not approve it from the list. */
export const needsALook = ({ proposal, assessment, approvedByMe }: QueueItem): boolean =>
  assessment.tier === 3 || approvedByMe || assessment.doubts.length > 0 || proposal.bankVerifiedBy !== undefined;

const oldestFirst = (a: Proposal, b: Proposal): number => a.receivedAt.localeCompare(b.receivedAt);

export function groupQueue(books: Books, actorId: string): QueueGroups {
  const items: readonly QueueItem[] = books.proposals
    .filter((proposal) => proposal.status === "PENDING")
    .toSorted(oldestFirst)
    .map((proposal) => ({
      proposal,
      assessment: assess(books, proposal),
      approvedByMe: proposal.approvals.some((approval) => approval.by === actorId),
      secondPerson: whyNotAlone(books, proposal, actorId),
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
