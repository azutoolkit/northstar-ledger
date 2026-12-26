import { type Books, customerName } from "@/ledger/books";
import { invoiceTotal } from "@/ledger/invoices";
import { type RepeatingInvoice, repeatingStatus } from "@/ledger/repeating";
import { DocumentRow } from "@/features/shared/document-row";
import type { useRowFocus } from "@/features/shared/use-row-focus";
import { howLabel, itemsLabel, nextLabel } from "./describe";

interface RepeatingRowsProps extends Pick<ReturnType<typeof useRowFocus>, "register" | "remember"> {
  /** Where they are of several customers, whose names are needed. */
  readonly books?: Books;
  readonly repeating: readonly RepeatingInvoice[];
  readonly openId: string | null;
  readonly onOpen: (id: string) => void;
}

export const RepeatingRows = ({ books, repeating, openId, register, remember, onOpen }: RepeatingRowsProps) =>
  repeating.map((one) => (
    <li key={one.id} className="border-b last:border-b-0">
      <DocumentRow
        ref={register(one.id)}
        title={books ? customerName(books, one.customerId) : itemsLabel(one)}
        detail={books ? `${howLabel(one)}: ${itemsLabel(one)}` : howLabel(one)}
        amount={invoiceTotal(one)}
        status={<span className="text-muted">{nextLabel(one)}</span>}
        voided={repeatingStatus(one) === "Ended"}
        isOpen={openId === one.id}
        onOpen={() => onOpen(one.id)}
        onFocus={() => remember(one.id)}
      />
    </li>
  ));
