import { type Chart, accountName } from "./accounts";
import type { IsoDate } from "./calendar";
import { quoted } from "./csv";
import type { JournalEntry } from "./journal";
import type { Cents } from "./money";

const HEAD = ["Date", "Entry", "Account number", "Account", "Debit", "Credit", "Description", "Takes back entry"];

const amountText = (amount: Cents): string => (amount === 0 ? "" : (amount / 100).toFixed(2));

/** Every line of the journal in a span of days, for a spreadsheet or for software Northstar does not know. */
export function journalCsv(accounts: Chart, journal: readonly JournalEntry[], from: IsoDate, to: IsoDate): string {
  const numbers = new Map(journal.map(({ id, number }) => [id, number]));
  const rows = journal
    .filter(({ postingDate }) => from <= postingDate && postingDate <= to)
    .sort((a, b) => a.number - b.number)
    .flatMap(({ postingDate, number, lines, description, reversesId }) =>
      lines.map(({ account, debit, credit }) => [
        postingDate, String(number), account, accountName(accounts, account), amountText(debit), amountText(credit), description, String((reversesId && numbers.get(reversesId)) ?? ""),
      ]),
    );
  return [HEAD, ...rows].map((cells) => `${cells.map(quoted).join(",")}\r\n`).join("");
}
