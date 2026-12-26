"use client";

import { useMemo, useState } from "react";
import { today } from "@/data/clock";
import { useLedger } from "@/data/use-ledger";
import { type Books, customerName, findById, personName } from "@/ledger/books";
import { type DepositRequest, isOpenRequest, requestLabel } from "@/ledger/deposit-requests";
import { paperFile, requestPaper } from "@/ledger/paper";
import { type Action, useActions } from "@/features/command/actions";
import { DeliverySection } from "@/features/invoices/delivery";
import { SendDocument } from "@/features/invoices/send-document";
import { Confirm } from "@/features/shared/confirm";
import { Facts } from "@/features/shared/facts";
import { longDate, shortDate } from "@/features/shared/format";
import { Money } from "@/features/shared/money";
import { Button } from "@/ui/button";
import { DrawerLayout } from "@/ui/sheet";
import { DepositLink } from "./deposit-link";
import { useRequestCommands } from "./use-request-commands";

export function requestStatus(request: DepositRequest): string {
  if (request.withdrawn) return "Withdrawn";
  if (!isOpenRequest(request)) return "Paid";
  return `${request.dueDate < today() ? "Was to be paid by" : "To be paid by"} ${shortDate(request.dueDate)}`;
}

/** What a customer was asked to pay ahead. It cannot be edited: a wrong one is withdrawn, and another one is made. */
export function RequestDetails({ books, request }: { readonly books: Books; readonly request: DepositRequest }) {
  const { mayChange } = useLedger();
  const send = useRequestCommands();
  const [mode, setMode] = useState<"read" | "send" | "withdraw">("read");
  const isOpen = mayChange && isOpenRequest(request);
  useActions(useMemo<readonly Action[]>(() => (isOpen ? [{ id: "send-request", label: "Send this deposit request", shortcut: "S", group: "Here", run: () => setMode("send") }] : []), [isOpen]));

  const document = { kind: "request", id: request.id } as const;
  const back = () => setMode("read");
  if (mode === "send") return <SendDocument books={books} document={document} customerId={request.customerId} paperFor={(company) => requestPaper(books, company, request)} onDone={back} />;

  const deposit = request.depositId === undefined ? undefined : findById(books.deposits, request.depositId);
  const footer = mode === "withdraw" ? (
    <Confirm
      text="Its page will say that nothing is to be paid. The number stays used." label="Withdraw request" onCancel={back}
      onConfirm={() => void send({ type: "withdraw_deposit_request", requestId: request.id, revision: request.revision })}
    />
  ) : (
    <div className="flex gap-2">
      <Button variant="primary" shortcut="S" className="flex-1" onClick={() => setMode("send")}>Send</Button>
      <Button variant="danger" onClick={() => setMode("withdraw")}>Withdraw</Button>
    </div>
  );
  return (
    <DrawerLayout title={customerName(books, request.customerId)} subtitle={requestLabel(request)} footer={isOpen ? footer : undefined}>
      <div className="mt-2 mb-6">
        <Money amount={request.amount} className="text-figure font-medium" />
        <p className="mt-1 text-pretty text-muted">{requestStatus(request)}{isOpenRequest(request) && ". When it arrives at the bank, match it there. What is paid online arrives by itself."}</p>
      </div>
      <Facts
        items={[
          ["For", <span key="for" className="wrap-anywhere">{request.description}</span>],
          ["Date", longDate(request.on)],
          ["Pay by", longDate(request.dueDate)],
          ["Prepared by", personName(books, request.preparedBy)],
          ...(deposit ? ([["Paid with", <DepositLink key="deposit" deposit={deposit}>Deposit of {shortDate(deposit.on)}</DepositLink>]] as const) : []),
        ]}
      />
      <DeliverySection books={books} document={document} fileName={paperFile({ request: true, number: String(request.number) })} />
    </DrawerLayout>
  );
}
