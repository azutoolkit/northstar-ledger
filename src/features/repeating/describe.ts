import { type RepeatingInvoice, type Rhythm, repeatingStatus } from "@/ledger/repeating";
import { mediumDate } from "@/features/shared/format";

export const RHYTHM_NAMES = { WEEK: "Every week", MONTH: "Every month", QUARTER: "Every quarter", YEAR: "Every year" } as const satisfies Record<Rhythm, string>;

/** "Next on Jan 31, 2027" */
export const nextLabel = (repeating: RepeatingInvoice): string => (repeating.nextOn ? `Next on ${mediumDate(repeating.nextOn)}` : repeatingStatus(repeating));

/** "Every month, as a draft" */
export const howLabel = ({ every, sends }: RepeatingInvoice): string => `${RHYTHM_NAMES[every]}, ${sends ? "sent by itself" : "as a draft"}`;

export const itemsLabel = ({ items }: RepeatingInvoice): string => items.map(({ description }) => description).join(", ");
