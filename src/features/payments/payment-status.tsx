import type { PaymentRun } from "@/ledger/payment-runs";
import { plural, shortDate } from "@/features/shared/format";

function wordsFor({ status, way, releases, sentOn, items }: PaymentRun): string {
  const paid = items.filter((item) => item.status === "PAID").length;
  switch (status) {
    case "PREPARED":
      return releases.length > 0 ? "Needs a second person" : "Waits to be released";
    case "RELEASED":
      return way === "FILE" ? "Ready for the bank" : paid > 0 ? `${paid} of ${items.length} sent` : "Released, not sent yet";
    case "SENT":
      return `Sent${sentOn ? ` ${shortDate(sentOn)}` : ""}${items.length > 1 ? `, ${plural(paid, "bill", "bills")} paid` : ""}`;
    case "CANCELLED":
      return "Cancelled";
  }
}

export function PaymentStatusText({ run }: { readonly run: PaymentRun }) {
  const back = run.items.filter(({ status }) => status === "RETURNED").length;
  const refused = run.items.filter(({ status }) => status === "REFUSED").length;
  if (back > 0 || refused > 0) return <span className="text-stop">{[back > 0 && `${back} came back`, refused > 0 && `${refused} refused`].filter(Boolean).join(", ")}</span>;
  if (run.trouble) return <span className="text-stop">Not sent yet</span>;
  return <span className="text-muted">{wordsFor(run)}</span>;
}
