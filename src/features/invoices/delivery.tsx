"use client";

import { useState } from "react";
import { type CustomerMail, type SentDocument, useDelivery } from "@/data/use-delivery";
import { useWork } from "@/data/use-work";
import { type Books, personName } from "@/ledger/books";
import { Section } from "@/features/shared/facts";
import { dateTime } from "@/features/shared/format";
import { Button } from "@/ui/button";
import { cx } from "@/ui/cx";
import { saveFile } from "@/ui/save-file";
import { useToasts } from "@/ui/toast";

const STATUS = { WAITING: "On its way", SENT: "Sent", REFUSED: "Could not be sent" } as const satisfies Record<CustomerMail["status"], string>;

interface DeliverySectionProps {
  readonly books: Books;
  readonly document: SentDocument;
  /** What its PDF is called, without the ending. */
  readonly fileName: string;
}

/** How an invoice or a deposit request reached its customer: the mails, the private link and the PDF. */
export function DeliverySection({ books, document, fileName }: DeliverySectionProps) {
  const sent = useDelivery(document);
  const work = useWork();
  const { show } = useToasts();
  const [isBusy, setIsBusy] = useState(false);
  if (!sent) return null;
  const { delivery, isFailed, reload, pdf } = sent;

  const busily = async (task: () => Promise<void>) => {
    setIsBusy(true);
    await task().catch(() => show({ text: "That did not work. Try again.", tone: "problem" }));
    setIsBusy(false);
  };
  const copy = async (link: string, text: string) => {
    await navigator.clipboard.writeText(link);
    show({ text });
  };
  const newLink = (text: string) =>
    busily(async () => {
      const made = await work?.ask((client, by) => client.renewLink({ ...by, document }));
      if (made && !made.ok) return show({ text: made.error.message, tone: "problem" });
      if (made?.value.link) await copy(made.value.link, text);
    });
  const link = delivery?.link;

  return (
    <Section title="Sent to the customer">
      {isFailed && <p className="text-muted">This did not load. <button type="button" onClick={reload} className="text-ink underline underline-offset-3">Try again</button></p>}
      {delivery && (
        <>
          {delivery.mails.length === 0 && <p className="text-muted">Not by email yet.</p>}
          <ul className="space-y-2.5">
            {delivery.mails.map((mail) => (
              <li key={mail.id}>
                <p className="wrap-anywhere">{mail.email}</p>
                <p className={cx(mail.status === "REFUSED" ? "text-stop" : "text-muted")}>
                  {STATUS[mail.status]}, {dateTime(mail.askedAt)}, by {personName(books, mail.sentBy)}
                </p>
              </li>
            ))}
          </ul>
          <div className="mt-4 flex flex-wrap gap-2">
            <Button disabled={isBusy} onClick={() => void busily(async () => saveFile(await pdf(), `${fileName}.pdf`))}>Download PDF</Button>
            {link && <Button onClick={() => void busily(() => copy(link, "Link copied"))}>Copy link</Button>}
            {work && (
              <Button variant={link ? "ghost" : "secondary"} disabled={isBusy} onClick={() => void newLink(link ? "New link copied. The old one stopped working." : "Link copied")}>
                {link ? "Replace link" : "Copy link"}
              </Button>
            )}
          </div>
        </>
      )}
    </Section>
  );
}
