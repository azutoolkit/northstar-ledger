import type { CustomerMail } from "@/data/use-delivery";
import { type Books, personName } from "@/ledger/books";
import { dateTime } from "@/features/shared/format";

const STATUS = { WAITING: "On its way", SENT: "Sent", REFUSED: "Could not be sent" } as const satisfies Record<CustomerMail["status"], string>;

/** The mails something went out with, the newest first, and what became of each. */
export function MailList({ books, mails }: { readonly books: Books; readonly mails: readonly CustomerMail[] }) {
  if (mails.length === 0) return <p className="text-muted">Not by email yet.</p>;
  return (
    <ul className="space-y-2.5">
      {mails.map((mail) => (
        <li key={mail.id}>
          <p className="wrap-anywhere">{mail.email}</p>
          <p className={mail.status === "REFUSED" ? "text-stop" : "text-muted"}>
            {STATUS[mail.status]}, {dateTime(mail.askedAt)}, by {personName(books, mail.sentBy)}
          </p>
        </li>
      ))}
    </ul>
  );
}
